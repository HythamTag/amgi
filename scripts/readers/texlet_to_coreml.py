#!/usr/bin/env python3
"""Turns the TeXlet formula reader (ONNX) into two Core ML models.

    python3 texlet_to_coreml.py <folder with encoder.onnx and decoder.onnx> <output folder>

Encoder: one picture `image` [1, 1, 384, 384] -> `cross_k_0`, `cross_v_0`,
`cross_k_1`, `cross_v_1`, each [1, 16, 144, 24].

Decoder: one step. `token` [1], `position` [1], `past` [4, 16, LENGTH, 24] (k and
v of both layers), `mask` [1, 1, 1, LENGTH + 1] and the four outputs of the
encoder -> `logits` [1, 732] and `new` [4, 16, 1, 24], which belongs into `past`
at `position`.

Needs only coremltools, onnx and numpy, on macOS or Linux. TeXlet is
AGPL-3.0-only, see https://huggingface.co/aloudreader/texlet.
"""
import sys
from pathlib import Path

import coremltools as ct
import numpy as np
import onnx
from coremltools.converters.mil import Builder as mb
from coremltools.converters.mil.mil import types
from onnx import numpy_helper

LENGTH = 384
HEADS, HEAD, WIDTH = 16, 24, 384
TARGET = ct.target.iOS18
FLOAT = {onnx.TensorProto.FLOAT: np.float32, onnx.TensorProto.INT64: np.int64, onnx.TensorProto.BOOL: np.bool_}


def attributes(node):
    return {a.name: onnx.helper.get_attribute_value(a) for a in node.attribute}


def folded(node, x, a):
    """The value of a node whose inputs are all known, or None."""
    match node.op_type:
        case "Constant":
            return numpy_helper.to_array(a["value"])
        case "Cast":
            return x[0].astype(FLOAT[a["to"]])
        case "Mul":
            return x[0] * x[1]
        case "Reshape":
            size = int(np.prod(x[1]))
            # Blocks of 32 can end with padding.
            return x[0].reshape(-1)[:size].reshape(x[1]) if size > 0 else x[0].reshape(x[1])
        case "Transpose":
            return x[0].transpose(a["perm"])
        case "Gather":
            return np.take(x[0], x[1], axis=a.get("axis", 0))
        case "Unsqueeze":
            return np.expand_dims(x[0], tuple(int(i) for i in np.atleast_1d(x[1])))
        case "Concat":
            return np.concatenate([np.atleast_1d(i) for i in x], axis=a["axis"])
        case "ConstantOfShape":
            value = numpy_helper.to_array(a["value"]) if "value" in a else np.zeros(1, np.float32)
            return np.full(x[0], value[0])
        case "Equal":
            return x[0] == x[1]
        case "Where":
            return np.where(*x)
        case "Slice":
            steps = x[4] if len(x) > 4 else np.ones_like(x[1])
            axes = x[3] if len(x) > 3 else np.arange(len(x[1]))
            cut = [slice(None)] * x[0].ndim
            for start, end, axis, step in zip(x[1], x[2], axes, steps):
                end = None if step < 0 and end < -x[0].shape[axis] else int(end)
                cut[int(axis)] = slice(int(start), end, int(step))
            return x[0][tuple(cut)]
    return None


def weights(graph):
    """Everything in the graph that does not depend on an input."""
    known = {i.name: numpy_helper.to_array(i) for i in graph.initializer}
    for node in graph.node:
        if all(i in known for i in node.input if i):
            value = folded(node, [known[i] for i in node.input if i], attributes(node))
            if value is not None:
                known[node.output[0]] = value
    return known


def encoder(path):
    graph = onnx.load(path).graph

    @mb.program(input_specs=[mb.TensorSpec(shape=(1, 1, 384, 384), dtype=types.fp16)], opset_version=TARGET)
    def program(image):
        known = weights(graph)
        live = {"pixel_values": mb.cast(x=image, dtype="fp32")}
        for node in graph.node:
            out, a = node.output[0], attributes(node)
            if out in known:
                continue
            names = [i for i in node.input if i]
            if node.op_type == "Shape":
                known[out] = np.array(live[names[0]].shape, np.int64)
                continue
            if all(i in known for i in names):
                known[out] = folded(node, [known[i] for i in names], a)
                assert known[out] is not None, node.op_type
                continue
            x = [live[i] if i in live else known[i] for i in names]
            live[out] = layer(node.op_type, x, a)
        return tuple(mb.identity(x=live[o.name], name=o.name) for o in graph.output)

    return program


def number(x):
    return x.astype(np.float32) if isinstance(x, np.ndarray) and x.dtype != np.float32 else x


def layer(kind, x, a):
    match kind:
        case "Conv":
            top, left, bottom, right = a["pads"]
            more = {"bias": x[2]} if len(x) > 2 else {}
            return mb.conv(
                x=x[0], weight=x[1], strides=a["strides"], dilations=a["dilations"], groups=a["group"],
                pad_type="custom", pad=[top, bottom, left, right], **more,
            )
        case "Relu":
            return mb.relu(x=x[0])
        case "Add":
            return mb.add(x=number(x[0]), y=number(x[1]))
        case "Mul":
            return mb.mul(x=number(x[0]), y=number(x[1]))
        case "MatMul":
            return mb.matmul(x=x[0], y=x[1])
        case "Concat":
            return mb.concat(values=x, axis=a["axis"])
        case "MaxPool":
            assert not any(a["pads"]) and a["strides"] == [1, 1]
            return mb.max_pool(x=x[0], kernel_sizes=a["kernel_shape"], strides=[1, 1], pad_type="valid")
        case "Pad":
            half = len(x[1]) // 2
            assert not x[1][: half - 2].any() and not x[1][half:-2].any()
            return mb.pad(x=x[0], pad=np.stack([x[1][half - 2:half], x[1][-2:]], 1).reshape(-1).astype(np.int32), mode="constant", constant_val=0.0)
        case "Expand":
            reps = [int(want) if have == 1 and want > 1 else 1 for have, want in zip(x[0].shape, x[1])]
            return mb.tile(x=x[0], reps=reps)
        case "Reshape":
            return mb.reshape(x=x[0], shape=x[1].astype(np.int32))
        case "Transpose":
            return mb.transpose(x=x[0], perm=a["perm"])
    raise ValueError(kind)


def decoder(path):
    graph = onnx.load(path).graph
    known = weights(graph)
    # The matrices have lost their names, but their order is the one of the layers.
    matrices = [i for n in graph.node if n.op_type == "MatMul" for i in n.input if i in known]
    kinds = ["self_attn.k_proj", "self_attn.v_proj", "self_attn.q_proj", "self_attn.out_proj",
             "encoder_attn.q_proj", "encoder_attn.out_proj", "fc1", "fc2"]
    order = [f"layers.{n}.{kind}" for n in range(2) for kind in kinds] + ["lm_head"]
    assert len(matrices) == len(order)
    matrix = dict(zip(order, matrices))
    w = lambda name: known[f"m.decoder.{name}"].astype(np.float32)

    def linear(x, name):
        weight = known[matrix[name]].T.astype(np.float32)
        return mb.linear(x=x, weight=weight, **({} if name == "lm_head" else {"bias": w(name + ".bias")}))

    def norm(x, name):
        return mb.layer_norm(x=x, axes=[-1], gamma=w(name + ".weight"), beta=w(name + ".bias"), epsilon=1e-5)

    def heads(x):
        return mb.transpose(x=mb.reshape(x=x, shape=[1, -1, HEADS, HEAD]), perm=[0, 2, 1, 3])

    def attention(q, k, v, mask, name):
        score = mb.matmul(x=mb.mul(x=q, y=np.float32(HEAD ** -0.5)), y=k, transpose_y=True)
        if mask is not None:
            score = mb.add(x=score, y=mask)
        x = mb.matmul(x=mb.softmax(x=score, axis=-1), y=v)
        return linear(mb.reshape(x=mb.transpose(x=x, perm=[0, 2, 1, 3]), shape=[1, 1, WIDTH]), name + ".out_proj")

    cross = [mb.TensorSpec(shape=(1, HEADS, 144, HEAD), dtype=types.fp16) for _ in range(4)]

    @mb.program(input_specs=[
        mb.TensorSpec(shape=(1,), dtype=types.int32), mb.TensorSpec(shape=(1,), dtype=types.int32),
        mb.TensorSpec(shape=(4, HEADS, LENGTH, HEAD), dtype=types.fp16), mb.TensorSpec(shape=(1, 1, 1, LENGTH + 1), dtype=types.fp16),
        *cross,
    ], opset_version=TARGET)
    def program(token, position, past, mask, cross_k_0, cross_v_0, cross_k_1, cross_v_1):
        wide = lambda x: mb.cast(x=x, dtype="fp32")
        mask, crosses = wide(mask), [(wide(cross_k_0), wide(cross_v_0)), (wide(cross_k_1), wide(cross_v_1))]
        olds = mb.split(x=wide(past), num_splits=4, axis=0)
        words = (w("embed_tokens.weight") * np.float32(WIDTH ** 0.5)).astype(np.float32)
        x = mb.add(x=mb.gather(x=words, indices=token, axis=0),
                   y=mb.gather(x=w("embed_positions.weight")[2:LENGTH + 2], indices=position, axis=0))
        x = norm(mb.expand_dims(x=x, axes=[0]), "layernorm_embedding")
        new = []
        for n in range(2):
            here = f"layers.{n}"
            y = norm(x, here + ".self_attn_layer_norm")
            k, v, q = (heads(linear(y, f"{here}.self_attn.{part}")) for part in ("k_proj", "v_proj", "q_proj"))
            new += [k, v]
            # What was before, and this sign last.
            k = mb.concat(values=[olds[2 * n], k], axis=2)
            v = mb.concat(values=[olds[2 * n + 1], v], axis=2)
            x = mb.add(x=x, y=attention(q, k, v, mask, here + ".self_attn"))
            y = norm(x, here + ".encoder_attn_layer_norm")
            q = heads(linear(y, here + ".encoder_attn.q_proj"))
            x = mb.add(x=x, y=attention(q, *crosses[n], None, here + ".encoder_attn"))
            y = mb.gelu(x=linear(norm(x, here + ".final_layer_norm"), here + ".fc1"), mode="EXACT")
            x = mb.add(x=x, y=linear(y, here + ".fc2"))
        logits = linear(norm(x, "layer_norm"), "lm_head")
        return (mb.reshape(x=logits, shape=[1, -1], name="logits"), mb.concat(values=new, axis=0, name="new"))

    return program


def save(program, path):
    model = ct.convert(program, convert_to="mlprogram", minimum_deployment_target=TARGET,
                       compute_precision=ct.precision.FLOAT16, skip_model_load=True)
    model.short_description = "TeXlet, a reader for formulas. AGPL-3.0-only, https://github.com/vacuum-in/texlet"
    model.license = "AGPL-3.0-only"
    model.save(str(path))
    return model


if __name__ == "__main__":
    source, target = Path(sys.argv[1]), Path(sys.argv[2])
    target.mkdir(parents=True, exist_ok=True)
    save(encoder(source / "encoder.onnx"), target / "texlet_enc.mlpackage")
    save(decoder(source / "decoder.onnx"), target / "texlet_dec.mlpackage")

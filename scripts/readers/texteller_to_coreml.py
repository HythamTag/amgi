#!/usr/bin/env python3
"""Turns the TexTeller formula reader (ONNX) into two Core ML models.

    python3 texteller_to_coreml.py <folder with the two ONNX files> <output folder>

Encoder: one picture `image` [1, 1, 448, 448] -> `k0`, `v0` ... `k11`, `v11`,
each [1, 16, 785, 64]: what the decoder needs from the picture.

Decoder: one step. `token` [1], `position` [1], `past` [24, 16, LENGTH, 64] (k and
v of the twelve layers), `mask` [1, 1, 1, LENGTH + 1] and all of the encoder ->
`logits` [1, 15000] and `new` [24, 16, 1, 64], which belongs into `past` at
`position`.

The large tables are kept in 8 bits. That read 50 of 73 test formulas right, as
many as with the full numbers; with 4 bits it was 37.

Needs only coremltools, onnx and numpy, on macOS or Linux. TexTeller is
Apache-2.0, see https://huggingface.co/OleehyO/TexTeller.
"""
import sys
from pathlib import Path

import coremltools as ct
import coremltools.optimize.coreml as cto
import numpy as np
import onnx
from coremltools.converters.mil import Builder as mb
from coremltools.converters.mil.mil import types
from onnx import numpy_helper

LENGTH = 200
LAYERS, SIDE, PLACES = 12, 448, 785
HEADS, HEAD, WIDTH = 16, 64, 1024
EYE_HEADS, EYE_WIDTH = 12, 768
SIGNS = 15000
TARGET = ct.target.iOS18


def array(tensor):
    value = numpy_helper.to_array(tensor)
    return value.astype(np.float32) if value.dtype == np.float16 else value


def with_bias(nodes, known, name):
    """Matrices have lost their names, but not the numbers that are added after them."""
    users, found = {}, {}
    for node in nodes:
        for i in node.input:
            users.setdefault(i, []).append(node)
    for node in nodes:
        matrix = next((i for i in node.input if i in known), None) if node.op_type == "MatMul" else None
        if matrix is None:
            continue
        added = [i for user in users.get(node.output[0], []) if user.op_type == "Add" for i in user.input if i in known]
        if added:
            found[name(added[0]).replace(".bias", ".weight")] = known[matrix].T
        elif known[matrix].shape[-1] == SIGNS:
            found["output_projection.weight"] = known[matrix].T
    return found


def encoder_weights(path):
    graph = onnx.load(path).graph
    known = {i.name: array(i) for i in graph.initializer}
    made = {o: node for node in graph.node for o in node.output}
    found = {k: v for k, v in known.items() if not k.startswith("onnx::") and v.size > 1}
    found |= with_bias(graph.node, known, lambda name: name)

    def matrix(name):
        """The matrix that a value was multiplied with last."""
        while True:
            node = made[name]
            own = [i for i in node.input if i in known] if node.op_type == "MatMul" else []
            if own:
                return known[own[0]].T
            name = node.input[0]

    # Those of the attention have no numbers added. They are found from its softmax.
    for layer, node in enumerate(n for n in graph.node if n.op_type == "Softmax"):
        score = made[node.input[0]]
        while score.op_type != "MatMul":
            score = made[score.input[0]]
        use = next(n for n in graph.node if n.op_type == "MatMul" and node.output[0] in n.input)
        value = next(i for i in use.input if i != node.output[0])
        for part, name in (("query", score.input[0]), ("key", score.input[1]), ("value", value)):
            found[f"encoder.layer.{layer}.attention.attention.{part}.weight"] = matrix(name)
    return found


def decoder_weights(path):
    graph = onnx.load(path).graph
    known = {i.name: array(i) for i in graph.initializer}
    # The half that still looks at the picture itself, not at what it kept.
    branch = next(a.g for n in graph.node if n.op_type == "If" for a in n.attribute if a.name == "else_branch")
    known |= {i.name: array(i) for i in branch.initializer}
    before = {o: node.input[0] for node in graph.node if node.op_type == "Cast" for o in node.output}
    known |= {o: known[i] for o, i in before.items() if i in known}

    def plain(name):
        return before.get(name, name).replace("_merged_0", "").replace("decoder.model.decoder.", "")

    found = {plain(k): v for k, v in known.items() if "model.decoder." in k and v.size > 1}
    return found | with_bias(branch.node, known, plain)


class Parts:
    """The layers that both halves are made of."""

    def __init__(self, weights):
        self.weights = weights

    def linear(self, x, name):
        bias = self.weights.get(name + ".bias")
        return mb.linear(x=x, weight=self.weights[name + ".weight"].astype(np.float32), **({} if bias is None else {"bias": bias.astype(np.float32)}))

    def norm(self, x, name, small):
        return mb.layer_norm(x=x, axes=[-1], gamma=self.weights[name + ".weight"], beta=self.weights[name + ".bias"], epsilon=np.float32(small))


def heads(x, count, size):
    return mb.transpose(x=mb.reshape(x=x, shape=[1, -1, count, size]), perm=[0, 2, 1, 3])


def attention(q, k, v, width, size, mask=None):
    score = mb.matmul(x=mb.mul(x=q, y=np.float32(size ** -0.5)), y=k, transpose_y=True)
    if mask is not None:
        score = mb.add(x=score, y=mask)
    return mb.reshape(x=mb.transpose(x=mb.matmul(x=mb.softmax(x=score, axis=-1), y=v), perm=[0, 2, 1, 3]), shape=[1, -1, width])


def encoder(eye, words):
    see, read = Parts(eye), Parts(words)

    @mb.program(input_specs=[mb.TensorSpec(shape=(1, 1, SIDE, SIDE), dtype=types.fp16)], opset_version=TARGET)
    def program(image):
        x = mb.conv(
            x=mb.cast(x=image, dtype="fp32"), weight=eye["embeddings.patch_embeddings.projection.weight"],
            bias=eye["embeddings.patch_embeddings.projection.bias"], strides=[16, 16], pad_type="valid",
        )
        x = mb.transpose(x=mb.reshape(x=x, shape=[1, EYE_WIDTH, PLACES - 1]), perm=[0, 2, 1])
        x = mb.add(x=mb.concat(values=[eye["embeddings.cls_token"], x], axis=1), y=eye["embeddings.position_embeddings"])
        for n in range(LAYERS):
            here = f"encoder.layer.{n}."
            y = see.norm(x, here + "layernorm_before", 1e-12)
            q, k, v = (heads(see.linear(y, f"{here}attention.attention.{part}"), EYE_HEADS, HEAD) for part in ("query", "key", "value"))
            x = mb.add(x=x, y=see.linear(attention(q, k, v, EYE_WIDTH, HEAD), here + "attention.output.dense"))
            y = see.linear(see.norm(x, here + "layernorm_after", 1e-12), here + "intermediate.dense")
            x = mb.add(x=x, y=see.linear(mb.gelu(x=y, mode="EXACT"), here + "output.dense"))
        x = see.norm(x, "layernorm", 1e-12)
        return tuple(
            mb.identity(x=heads(read.linear(x, f"layers.{n}.encoder_attn.{part}_proj"), HEADS, HEAD), name=f"{part}{n}")
            for n in range(LAYERS) for part in "kv"
        )

    return program


def decoder(words):
    read = Parts(words)
    seen = [mb.TensorSpec(shape=(1, HEADS, PLACES, HEAD), dtype=types.fp16) for _ in range(2 * LAYERS)]

    def program(token, position, past, mask, *crosses):
        def wide(x):
            return mb.cast(x=x, dtype="fp32")

        mask, olds = wide(mask), mb.split(x=wide(past), num_splits=2 * LAYERS, axis=0)
        x = mb.add(x=mb.gather(x=words["embed_tokens.weight"].astype(np.float32), indices=token, axis=0),
                   y=mb.gather(x=words["embed_positions.weight"].astype(np.float32)[2:LENGTH + 2], indices=position, axis=0))
        x = read.norm(mb.expand_dims(x=x, axes=[0]), "layernorm_embedding", 1e-5)
        new = []
        for n in range(LAYERS):
            here = f"layers.{n}."
            q, k, v = (heads(read.linear(x, f"{here}self_attn.{part}_proj"), HEADS, HEAD) for part in "qkv")
            new += [k, v]
            # What was before, and this sign last.
            k, v = (mb.concat(values=[old, one], axis=2) for old, one in ((olds[2 * n], k), (olds[2 * n + 1], v)))
            x = mb.add(x=x, y=read.linear(attention(q, k, v, WIDTH, HEAD, mask), here + "self_attn.out_proj"))
            x = read.norm(x, here + "self_attn_layer_norm", 1e-5)
            q = heads(read.linear(x, here + "encoder_attn.q_proj"), HEADS, HEAD)
            y = attention(q, wide(crosses[2 * n]), wide(crosses[2 * n + 1]), WIDTH, HEAD)
            x = read.norm(mb.add(x=x, y=read.linear(y, here + "encoder_attn.out_proj")), here + "encoder_attn_layer_norm", 1e-5)
            y = read.linear(mb.gelu(x=read.linear(x, here + "fc1"), mode="EXACT"), here + "fc2")
            x = read.norm(mb.add(x=x, y=y), here + "final_layer_norm", 1e-5)
        logits = read.linear(x, "output_projection")
        return mb.reshape(x=logits, shape=[1, -1], name="logits"), mb.concat(values=new, axis=0, name="new")

    # The builder takes the names of the inputs from the function.
    names = ["token", "position", "past", "mask"] + [f"{part}{n}" for n in range(LAYERS) for part in "kv"]
    scope = {"program": program}
    exec(f"def named({', '.join(names)}):\n    return program({', '.join(names)})", scope)
    return mb.program(input_specs=[
        mb.TensorSpec(shape=(1,), dtype=types.int32), mb.TensorSpec(shape=(1,), dtype=types.int32),
        mb.TensorSpec(shape=(2 * LAYERS, HEADS, LENGTH, HEAD), dtype=types.fp16), mb.TensorSpec(shape=(1, 1, 1, LENGTH + 1), dtype=types.fp16),
        *seen,
    ], opset_version=TARGET)(scope["named"])


def save(program, path):
    model = ct.convert(program, convert_to="mlprogram", minimum_deployment_target=TARGET,
                       compute_precision=ct.precision.FLOAT16, skip_model_load=True)
    small = cto.OpLinearQuantizerConfig(mode="linear_symmetric", dtype="int8", granularity="per_channel", weight_threshold=300_000)
    model = cto.linear_quantize_weights(model, config=cto.OptimizationConfig(global_config=small))
    model.short_description = "TexTeller 3, a reader for formulas. Apache-2.0, https://github.com/OleehyO/TexTeller"
    model.license = "Apache-2.0"
    model.save(str(path))
    return model


if __name__ == "__main__":
    source, target = Path(sys.argv[1]), Path(sys.argv[2])
    target.mkdir(parents=True, exist_ok=True)
    words = decoder_weights(source / "decoder_model_merged_fp16.onnx")
    save(encoder(encoder_weights(source / "encoder_model_fp16.onnx"), words), target / "texteller_enc.mlpackage")
    save(decoder(words), target / "texteller_dec.mlpackage")

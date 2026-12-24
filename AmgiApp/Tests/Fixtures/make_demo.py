"""Builds a small neutral collection for the screen tour."""
import os, random, sys, time
from anki.collection import Collection
out = sys.argv[1]
for s in ('', '-wal', '-shm'):
    if os.path.exists(out + s): os.remove(out + s)
random.seed(7)
col = Collection(out)
basic = col.models.by_name('Basic'); cloze = col.models.by_name('Cloze')
decks = {
 'Machine Learning::01 Basics': [('What is the bias–variance trade-off?','A simple model has high <b>bias</b>, a flexible model has high <b>variance</b>. The expected error is \\(\\text{bias}^2 + \\text{variance} + \\sigma^2\\).'),
   ('Write the closed-form solution of ridge regression.','\\[ w = (X^\\top X + \\lambda I)^{-1} X^\\top y \\]'),
   ('Why do we need a validation set?','To choose hyperparameters without looking at the test data.'),
   ('What does a kernel compute?','An inner product in a feature space: \\(k(x,x\') = \\phi(x)^\\top \\phi(x\')\\).')],
 'Machine Learning::02 Neural Networks': [('What does backpropagation compute?','The gradient of the loss with respect to every weight, using the chain rule from the output to the input.'),
   ('Why does a deep network need nonlinear activations?','Without them, the whole network is one linear map.'),
   ('What does a residual connection add?','The input of the block: \\(y = x + f(x)\\).')],
 'Robotics::Planning': [('Explain RRT in four steps.','<ol><li>Sample a random configuration.</li><li>Find the nearest node.</li><li>Extend by a step towards the sample.</li><li>Add it if the path is collision-free.</li></ol>'),
   ('When is A* optimal?','When the heuristic never overestimates the cost to the goal.')],
 'Robotics::Kinematics': [('What does the Jacobian relate?','Joint velocities and end-effector velocity: \\(\\dot x = J(q)\\,\\dot q\\).'),
   ('What happens at a singularity?','The Jacobian loses rank, so some directions of motion are lost.')],
 'French': [('la maison','the house'),('le livre','the book'),('apprendre','to learn'),('demain','tomorrow'),('la clé','the key')],
}
n = 0
for name, cards in decks.items():
    did = col.decks.id(name)
    for rep in range(6 if name != 'French' else 8):
        for f, b in cards:
            note = col.new_note(basic); note['Front'] = f if rep == 0 else f'{f} ({rep + 1})'; note['Back'] = b
            note.tags = [name.split('::')[0].replace(' ', '-').lower(), 'exam' if n % 3 == 0 else 'lecture']
            col.add_note(note, did); n += 1
did = col.decks.id('Machine Learning::01 Basics')
note = col.new_note(cloze); note['Text'] = 'Gradient descent moves the weights {{c1::against}} the gradient with a step size called the {{c2::learning rate}}.'
note.tags = ['machine-learning', 'lecture']; col.add_note(note, did)
# A plausible history: reviewed cards, some of them due.
now = int(time.time()); today = col.sched.today
cids = col.db.list('select id from cards order by id'); random.shuffle(cids)
rid = (now - 60 * 86400) * 1000
used = set()
for i, cid in enumerate(cids[: int(len(cids) * .72)]):
    ivl = random.choice([1, 2, 3, 5, 8, 12, 21, 34]); due = today + random.choice([-1, 0, 0, 1, 2, 3, 5, 8, 13])
    col.db.execute('update cards set type=2, queue=2, ivl=?, due=?, factor=?, reps=?, lapses=? where id=?', ivl, due, random.randrange(1900, 2800, 50), random.randrange(2, 9), random.choice([0, 0, 0, 1, 2]), cid)
for day in range(60, 0, -1):
    if random.random() < .15: continue
    for _ in range(random.randrange(4, 45)):
        r = (now - day * 86400 - random.randrange(0, 30000)) * 1000 + random.randrange(1000)
        if r in used: continue
        used.add(r)
        ease = random.choices([1, 2, 3, 4], [12, 10, 65, 13])[0]
        col.db.execute('insert into revlog values (?,?,?,?,?,?,?,?,?)', r, random.choice(cids), -1, ease, random.randrange(1, 40), 1, 2500, random.randrange(2500, 24000), 1)
print('cards', col.card_count(), 'revlog', col.db.scalar('select count() from revlog'))
col.close(downgrade=True)

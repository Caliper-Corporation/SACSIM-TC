"""
Parser for Cube .LIN transit line decks.

THE TRAP THIS EXISTS FOR. A LINE record does not hold one tidy NODES= list.
`NODES=` repeats many times within a single record, and per-segment attributes
are interleaved between the node numbers:

    NODES=3438, -5882, -3437, -5812, -4758, 16684, -16577, -4767, -5808, 16683,
    TF=2.01, NODES=-16682, TF=2.01, NODES=-16536, TF=2.01, NODES=-4743, ...

Grabbing every number after the first NODES= therefore reads 2.01 as two node
numbers and inflates the sequence beyond recognition. Measured on this deck: a
naive regex produced 39,164 "hops" of which only 37% resolved to a link, and
reported routes with 600 hops that actually have a few dozen.

Tokenize on commas and classify each token instead:
  NODES=<int>   a node, and the list continues
  <int>         a node, continuation of the current list
  KEYWORD=...   a per-segment attribute; its value is NOT a node

A LEADING MINUS means the vehicle passes the node without stopping. That sign
is the stop flag, so topology takes abs() while the stop list keeps the sign.
"""

import re

NUM = re.compile(r'^-?\d+$')

# A LINE keyword may carry a BRACKETED TIME-PERIOD INDEX, and the index is part
# of the name: HEADWAY is period 1, HEADWAY[2] is period 2, and so on across
# the model's five transit periods.
#
# Without `(?:\[\d+\])?` this pattern does not match "HEADWAY[3]" at all. The
# token then fails the numeric test too, so it is silently discarded -- no
# error, no warning, and an attrs dict that looks complete. Measured on the
# three delivered decks before the fix: every TIMEFAC[2..5] was lost (356, 376
# and 399 records each carry all four) along with 723, 1013 and 1088 indexed
# headways. Routes whose only headway is an indexed one, such as 2020's
# AMTRCC_A with just HEADWAY[3]=180, came out with no headway at all and would
# be filtered out of every period's transit network by a "Headway > 0" filter.
KV = re.compile(r'^([A-Za-z_]\w*(?:\[\d+\])?)\s*=\s*(.*)$', re.S)


def parse_lin(path):
    """Yield one dict per LINE record: name, attrs, nodes, stops, seg_attrs.

    nodes     ordered node numbers, sign stripped
    stops     True per node where the vehicle stops (unsigned in the deck)
    seg_attrs attribute dict captured at each node position, e.g. {"TF": 2.01}
    """
    text = open(path, encoding='latin-1').read()
    # records start at column 0; everything up to the next one belongs to it
    blocks = re.split(r'(?m)^(?=LINE\s)', text)
    out = []
    for blk in blocks:
        if not blk.lstrip().upper().startswith('LINE'):
            continue
        body = blk.lstrip()[4:]                    # drop the leading "LINE"
        attrs, nodes, stops, seg = {}, [], [], []
        pending = {}
        in_nodes = False
        for raw in body.split(','):
            tok = raw.strip()
            if not tok:
                continue
            m = KV.match(tok)
            if m:
                key, val = m.group(1).upper(), m.group(2).strip()
                if key == 'NODES':
                    in_nodes = True
                    if NUM.match(val):
                        nodes.append(abs(int(val)))
                        stops.append(not val.startswith('-'))
                        seg.append(pending)
                        pending = {}
                    continue
                if in_nodes:
                    # per-segment attribute; applies to the NEXT node
                    pending[key] = val
                else:
                    attrs[key] = val.strip('"')
                continue
            if NUM.match(tok) and in_nodes:
                nodes.append(abs(int(tok)))
                stops.append(not tok.startswith('-'))
                seg.append(pending)
                pending = {}
        out.append({
            'name': attrs.get('NAME', '?'),
            'attrs': attrs,
            'nodes': nodes,
            'stops': stops,
            'seg_attrs': seg,
        })
    return out


if __name__ == '__main__':
    import sys
    import collections
    p = (sys.argv[1] if len(sys.argv) > 1 else
         r'C:\projects\SACOG\from_client\SACSIM net\inputs\2020_tranline.lin')
    recs = parse_lin(p)
    hops = sum(max(len(r['nodes']) - 1, 0) for r in recs)
    nn = sorted(len(r['nodes']) for r in recs)
    print("LINE records : %d" % len(recs))
    print("total hops   : %d" % hops)
    print("nodes/route  : min %d  median %d  max %d"
          % (nn[0], nn[len(nn) // 2], nn[-1]))
    allnodes = {n for r in recs for n in r['nodes']}
    print("distinct nodes referenced: %d" % len(allnodes))
    stopct = sum(sum(1 for s in r['stops'] if s) for r in recs)
    print("stop visits  : %d of %d node visits" % (stopct, sum(len(r['nodes']) for r in recs)))
    segkeys = collections.Counter(k for r in recs for d in r['seg_attrs'] for k in d)
    print("per-segment attributes seen: %s" % dict(segkeys))

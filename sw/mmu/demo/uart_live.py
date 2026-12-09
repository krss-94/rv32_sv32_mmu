#!/usr/bin/env python3
"""Turn the sim's stderr ('UART: c' per byte) into a live console. Optional argv[1]: pause in seconds after each line
(for screen recording; it slows only the display). usage: <sim> build/demo.bin 3000000 2>&1 >/dev/null | python3 -I uart_live.py 0.6"""
import sys, time
pause = float(sys.argv[1]) if len(sys.argv) > 1 else 0.0
tag, buf = b'UART: ', b''
while True:
    chunk = sys.stdin.buffer.read1(65536)
    if not chunk:
        break
    buf += chunk
    i = 0
    while True:
        j = buf.find(tag, i)
        if j < 0 or j + len(tag) >= len(buf):
            buf = buf[j:] if j >= 0 else buf[max(i, len(buf) - len(tag) + 1):]
            break
        c = buf[j + len(tag):j + len(tag) + 1]
        sys.stdout.buffer.write(c); sys.stdout.flush()
        if c == b'\n' and pause:
            time.sleep(pause)
        i = j + len(tag) + 1
# SPDX-License-Identifier: Apache-2.0

import re,sys
d=open(sys.argv[1],errors='replace').read()
sys.stdout.write(''.join(re.findall(r'UART: (.)',d,re.S)))

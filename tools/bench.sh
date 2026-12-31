#!/bin/sh
# Pictures and drawing times of typical views, in three emulators at once: bench.sh [NAME]
# -> build/NAME_1.., one sheet each. Needs: tools/asm.sh 12 lev12. XC65, PYTHON: where those are, if not in the PATH
cd "$(dirname "$0")/.." && n=${1:-bench}
I='SPACE wait:50 SPACE wait:50 SPACE wait:60'
run() { sleep $1; powershell -NoProfile -File tools/test.ps1 -Emulator "${XC65:-xc65.exe}" -Timeout 75 -Prog lev12 -Keys "$I $3" -Out build/${n}_$2 > build/${n}_$2.log 2>&1; "${PYTHON:-python}" tools/sheet.py build/${n}_$2 >/dev/null; tail -n 1 build/${n}_$2.log; }
run 0 1 'go:1,1,1,E snap go:1,6,2,E snap SPACE wait:20 snap W wait:20 snap W wait:20 snap go:1,11,5,S snap go:1,1,13,E snap go:1,3,15,S snap' &
run 2 2 'go:2,3,12,S snap W wait:20 snap go:2,2,2,S snap W wait:20 snap go:2,20,2,E snap W wait:20 snap go:1,15,10,E snap go:1,18,13,E snap' &
run 4 3 'go:12,5,5,N snap go:12,8,9,E,128 snap go:12,8,9,E,0 snap go:12,13,10,E snap go:10,8,9,E snap go:12,4,18,W snap go:3,16,7,W snap go:12,8,10,E snap' &
wait

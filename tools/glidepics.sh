#!/bin/sh
# Pictures on the way and their drawing times, stopped one by one ("hold"), with the still ones before
# and after, in three emulators at once: glidepics.sh [NAME] -> build/NAME_1.. Needs: tools/asm.sh 12 lev12. XC65, PYTHON: where those are, if not in the PATH
cd "$(dirname "$0")/.." && n=${1:-glide}
I='SPACE wait:50 SPACE wait:50 SPACE wait:60'
run() { sleep $1; powershell -NoProfile -File tools/test.ps1 -Emulator "${XC65:-xc65.exe}" -Timeout 75 -Prog lev12 -Keys "$I $3" -Out build/${n}_$2 > build/${n}_$2.log 2>&1; "${PYTHON:-python}" tools/sheet.py build/${n}_$2 >/dev/null; tail -n 1 build/${n}_$2.log; }
three() { echo "go:$1 snap hold:1 $2 snap go:$1 hold:2 $2 snap $3 hold:0"; }
run 0 1 "$(three 1,6,2,E W) $(three 2,3,12,S W)" &
run 2 2 "$(three 12,8,9,E W) $(three 2,20,2,E D)" &
run 4 3 "$(three 12,5,5,N E) $(three 12,13,10,E Q)" &
wait

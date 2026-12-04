#!/bin/bash
# Unit-Test der Hostnamen-Bausteine aus src/payload/scripts/early.sh (laeuft auch in Git Bash).
# Aufruf: bash tests/test-hostname.sh
cd "$(dirname "$0")/../src/payload/scripts" || exit 1
eval "$(sed -n '/^sanitize() {/,/^}/p; /^nominal_gb() {/,/^}/p' early.sh)"
cpu_from() {
    local m="$1" best="" t
    m="${m%%@*}"; m="$(echo "$m" | tr '[:upper:]' '[:lower:]' | sed -e 's/([^)]*)//g')"
    eval "$(sed -n '/for t in \$m; do/,/^    done/p' early.sh)"
    best="$(sanitize "$best")"; echo "${best:0:12}"
}
FAIL=0
check() { if [ "$2" = "$3" ]; then echo "OK   $1 -> $3"; else echo "FAIL $1 -> $3 (erwartet $2)"; FAIL=1; fi; }

check "Celeron N5105"   n5105     "$(cpu_from 'Intel(R) Celeron(R) N5105 @ 2.00GHz')"
check "i5-8500T"        i5-8500t  "$(cpu_from 'Intel(R) Core(TM) i5-8500T CPU @ 2.10GHz')"
check "Ryzen 2400GE"    2400ge    "$(cpu_from 'AMD Ryzen 5 PRO 2400GE w/ Radeon Vega Graphics')"
check "12th Gen i5"     i5-1235u  "$(cpu_from '12th Gen Intel(R) Core(TM) i5-1235U')"
check "AMD GX-424CC"    gx-424cc  "$(cpu_from 'AMD GX-424CC SOC with Radeon(TM) R5E Graphics')"
check "J4125"           j4125     "$(cpu_from 'Intel(R) Celeron(R) J4125 CPU @ 2.00GHz')"

check "64GB eMMC"       64   "$(nominal_gb 62537072640)"
check "128GB SSD"       128  "$(nominal_gb 128035676160)"
check "120GB SSD"       120  "$(nominal_gb 120034123776)"
check "Hyper-V 127GiB"  128  "$(nominal_gb 136365211648)"
check "256GB NVMe"      256  "$(nominal_gb 256060514304)"
check "240GB SSD"       240  "$(nominal_gb 240057409536)"
check "500GB HDD"       500  "$(nominal_gb 500107862016)"
check "1TB"             1000 "$(nominal_gb 1000204886016)"
check "Exot 300GB"      300  "$(nominal_gb 300000000000)"

check "sanitize"        dell-n5105-8g-64g-a1b2 "$(sanitize 'Dell_N5105--8G-64G-A1B2-')"
exit $FAIL

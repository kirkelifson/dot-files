# Print one package name per line. In CI, compare against a catalog on stdin:
#   pkg rquery -a '%n' | awk -v check=FreeBSD -f packages/names.awk - packages/freebsd.txt
# Test FILENAME, not NR == FNR: an empty catalog must fail every lookup.
check && FILENAME == "-" { available[$0] = 1; next }
# archiso package lists may carry "!pkg" removal entries — never a lookup.
check && $0 ~ /^!/ { next }
{
    sub(/#.*/, "")
    sub(/^[[:space:]]+/, "")
    sub(/[[:space:]]+$/, "")
    if (!length) next
    if (!check) print
    else if (!($0 in available)) {
        print "::error::" check " package not found: " $0
        missing = 1
    }
}
END { if (missing) exit 1 }

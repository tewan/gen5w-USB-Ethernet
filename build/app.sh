#!/bin/bash
# The class that runs in front of added apps (app/src), as a jar for Dalvik.
# test/java has stand-ins for the few Android classes it uses: enough to compile against, and to test with.
# usage: app.sh <output file>
set -e
here=$(cd "$(dirname "$0")/.." && pwd) out=$1
t=$(mktemp -d)
javac --release 8 -Xlint:-options -d "$t" $(find "$here/app/src" "$here/test/java" -name '*.java')
java -cp "$t" gen5w.ethernet.FrontTest
rm -r "$t/android" "$t/com" "$t"/gen5w/ethernet/FrontTest*.class
dalvik-exchange --dex --output="$t/app.jar" "$t"
cp "$t/app.jar" "$out"
rm -r "$t"

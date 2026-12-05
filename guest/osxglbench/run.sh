#!/bin/sh
# Builds and runs glbench inside the Mac OS X guest (needs Xcode Tools).
# Run it from the folder CD:  sh /Volumes/GLBench/run.sh [test-prefix ...]
# Extra arguments can also be put in args.txt next to this script.
here=`dirname "$0"`
args="$*"
if [ -z "$args" ] && [ -f "$here/args.txt" ]; then
	args=`cat "$here/args.txt"`
fi
echo "GLBENCH BUILD start"
cc -O2 -Wall -o /tmp/glbench "$here/glbench.c" -framework GLUT -framework OpenGL -lobjc 2>&1
status=$?
echo "GLBENCH BUILD status $status"
if [ $status -ne 0 ]; then
	echo "GLBENCH EXIT build failed"
	exit 1
fi
/tmp/glbench -o /tmp/glbench.txt $args
echo "GLBENCH EXIT status $?"

#!/bin/bash
echo "HOME=$HOME"
echo "--- locate OpenStick-Builder ---"
BUILDER=$(find "$HOME" /root /opt -maxdepth 4 -type d -name 'OpenStick-Builder' 2>/dev/null | head -1)
echo "BUILDER=$BUILDER"
if [ -n "$BUILDER" ]; then
  echo "--- files/ output ---"
  ls -la "$BUILDER/files" 2>/dev/null || echo "(no files/ dir yet)"
  echo "--- git head ---"
  git -C "$BUILDER" log --oneline -1 2>/dev/null
fi
echo "--- disk free ---"
df -h "$HOME" | tail -1
echo "--- cores ---"
nproc
echo "--- clock ---"
date -u

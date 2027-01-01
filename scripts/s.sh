#!/bin/sh
# 使い方: scripts/s.sh 出力名 JSON [幅 高さ 列数]。前回の画像を誤って見ないよう先に消す
rm -f "shots/$1.jpg"
node scripts/shot.ts "$@" </dev/null 2>&1 | cut -c1-400 | head -14

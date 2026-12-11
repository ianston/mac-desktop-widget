#!/bin/bash
# 验证新浪行情接口可用性与字段格式
#
# 这个脚本快速检查：
#   1. 接口能否连通
#   2. GBK 编码能否正确解码
#   3. 关键字段位置是否与代码假设一致
#
# 用途：接口变动时快速定位问题

set -uo pipefail

REFERER="https://finance.sina.com.cn"
BASE="https://hq.sinajs.cn/list="

pass=0
fail=0

check() {
  local desc="$1" cond="$2"
  if [ "$cond" = "1" ]; then
    echo "  ✅ $desc"
    pass=$((pass+1))
  else
    echo "  ❌ $desc"
    fail=$((fail+1))
  fi
}

echo "=== 1. 外盘期货 hf_XAU ==="
RAW=$(curl -s -m 8 -H "Referer: $REFERER" "${BASE}hf_XAU")
TXT=$(printf '%s' "$RAW" | iconv -f gbk -t utf-8 2>/dev/null)
if [ -n "$TXT" ]; then
  BODY=$(printf '%s' "$TXT" | sed -n 's/.*="\(.*\)".*/\1/p')
  IFS=',' read -ra F <<< "$BODY"
  echo "  字段数: ${#F[@]}"
  echo "  [0]现价=${F[0]} [1]昨收=${F[1]} [6]时间=${F[6]} [13]名称=${F[13]}"
  check "现价是有效数字" "$(echo "${F[0]}" | grep -qE '^[0-9]+\.?[0-9]*$' && echo 1 || echo 0)"
  check "昨收是有效数字" "$(echo "${F[1]}" | grep -qE '^[0-9]+\.?[0-9]*$' && echo 1 || echo 0)"
  check "字段数 >= 14" "$([ ${#F[@]} -ge 14 ] && echo 1 || echo 0)"
else
  check "接口响应" 0
fi

echo
echo "=== 2. A股指数（批量） ==="
for sym in sh000001 sz399001 sz399006 sh000688; do
  RT=$(curl -s -m 8 -H "Referer: $REFERER" "${BASE}${sym}" | iconv -f gbk -t utf-8 2>/dev/null)
  BD=$(printf '%s' "$RT" | sed -n 's/.*="\(.*\)".*/\1/p')
  IFS=',' read -ra G <<< "$BD"
  # 指数格式: 0名称 1今开 2昨收 3现价 4最高 5最低 30日期 31时间
  NAME="${G[0]}"; CUR="${G[3]}"; PREV="${G[2]}"; HI="${G[4]}"; LO="${G[5]}"
  echo "  $sym: $NAME 现=$CUR 昨收=$PREV 高=$HI 低=$LO 字段数=${#G[@]}"
  check "$sym 字段数 >= 32" "$([ ${#G[@]} -ge 32 ] && echo 1 || echo 0)"
  check "$sym 现价 > 0" "$(echo "$CUR" | grep -qE '^[0-9]+\.?[0-9]*$' && [ "$(echo "$CUR > 0" | bc -l 2>/dev/null || echo 0)" = "1" ] && echo 1 || echo 0)"
done

echo
echo "=== 3. 批量混合请求 ==="
CNT=$(curl -s -m 10 -H "Referer: $REFERER" "${BASE}hf_XAU,sh000001,sz399001,sz399006,sh000688" | grep -c "hq_str")
echo "  返回条数: $CNT"
check "批量返回 5 条" "$([ "$CNT" -eq 5 ] && echo 1 || echo 0)"

echo
echo "=== 4. 备用源 gold-api ==="
GP=$(curl -s -m 8 "https://api.gold-api.com/price/XAU" 2>/dev/null)
echo "  $GP" | head -c 120; echo
check "gold-api 可用" "$(printf '%s' "$GP" | grep -q '"price"' && echo 1 || echo 0)"

echo
echo "------"
echo "通过 $pass 项，失败 $fail 项"
[ "$fail" -eq 0 ] && echo "✅ 所有检查通过" || echo "⚠️  有检查失败，接口可能已变动"
exit $([ "$fail" -eq 0 ] && echo 0 || echo 1)

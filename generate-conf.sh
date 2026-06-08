#!/bin/sh
# ----------------------------------------------------------------------
# 以 nginx.conf 模板为基础，把环境变量生成的域名转发规则原地替换进去，
# 产出最终生效的、单文件、无 include 的 /etc/nginx/nginx.conf。
#
# 这样 nginx 报错给出的行号可以直接对应到该文件的行，便于排错。
#
# 注入方式（env），两种写法可混用，单行即可：
#
#   1) 编号变量，每个一条规则：
#        FORWARD_1=xxx1.com=>1.2.3.4:443
#        FORWARD_2=xxx2.com=>5.6.7.8:8443
#
#   2) 单变量，逗号分隔多条规则：
#        FORWARD=xxx1.com=>1.2.3.4:443,xxx2.com=>5.6.7.8:8443
#
#   每条规则形如  "<SNI域名> <目标host:port>"，域名与目标之间用
#   '=>' / '->' / '=' / 空格 分隔均可。左侧以 '.' 开头可通配子域。
#
#   DEFAULT_TARGET    未命中任何规则时的默认目标。
#                     缺省为 $ssl_preread_server_name:443（原样透传到 443）。
# ----------------------------------------------------------------------
set -eu

TEMPLATE="${TEMPLATE:-/etc/nginx/nginx.conf.template}"
OUT="${1:-/etc/nginx/nginx.conf}"
PLACEHOLDER='@@DOMAIN_MAP@@'
DEFAULT_TARGET="${DEFAULT_TARGET:-\$ssl_preread_server_name:443}"

# map 规则片段（每行一条），先收集到这里
RULES_FILE="$(mktemp)"
trap 'rm -f "$RULES_FILE"' EXIT

# 追加一条规则到 $RULES_FILE；非法规则跳过并告警。
# 纯参数展开实现，不调用 awk/sed 等会读 stdin 的命令。
emit_rule() {
    raw="$1"
    rule=$raw
    while case "$rule" in *'=>'*) ;; *) false;; esac; do rule="${rule%%'=>'*} ${rule#*'=>'}"; done
    while case "$rule" in *'->'*) ;; *) false;; esac; do rule="${rule%%'->'*} ${rule#*'->'}"; done
    while case "$rule" in *'='*)  ;; *) false;; esac; do rule="${rule%%'='*} ${rule#*'='}";   done

    # shellcheck disable=SC2086
    set -- $rule
    domain="${1:-}"
    target="${2:-}"

    [ -z "$domain" ] && return 0

    if [ -z "$target" ]; then
        echo "generate-conf: 规则缺少目标 host:port，已跳过 -> '$raw'" >&2
        return 0
    fi
    case "$target" in
        *:*) ;;
        *)
            echo "generate-conf: 目标缺少端口，已跳过 -> '$raw'" >&2
            return 0
            ;;
    esac

    printf '%-32s%s;\n' "$domain" "$target" >> "$RULES_FILE"
}

# default 行始终在最前
printf '%-32s%s;\n' "default" "$DEFAULT_TARGET" >> "$RULES_FILE"

# 1) 编号变量 FORWARD_1 / FORWARD_2 / ...（按数字排序）
for name in $(env | sed -n 's/^\(FORWARD_[0-9][0-9]*\)=.*/\1/p' | sort -t_ -k2 -n); do
    eval "val=\${$name}"
    emit_rule "$val"
done

# 2) 单变量 FORWARD，逗号分隔多条
if [ -n "${FORWARD:-}" ]; then
    OLDIFS="$IFS"; IFS=','
    # shellcheck disable=SC2086
    set -- $FORWARD
    IFS="$OLDIFS"
    for r in "$@"; do
        emit_rule "$r"
    done
fi

# ---- 把占位行替换为收集到的规则，生成最终 nginx.conf（无 include）----
# 占位行所在处保留其前导缩进，逐条规则套用同样缩进。
# 同时把「由 env 生成的规则」所在的最终行号区间写入 MARK_FILE，
# 供启动脚本在 dump 时给这些行打 ENV 前缀、其余行打 CFG 前缀。
MARK_FILE="${MARK_FILE:-/run/domain_map.lines}"
awk -v rf="$RULES_FILE" -v ph="$PLACEHOLDER" -v mark="$MARK_FILE" '
    !done && index($0, ph) {
        indent = $0
        sub(ph ".*", "", indent)
        start = NR_OUT + 1
        while ((getline line < rf) > 0) {
            print indent line
            NR_OUT++
        }
        close(rf)
        end = NR_OUT
        print start " " end > mark
        done = 1
        next
    }
    { print; NR_OUT++ }
' "$TEMPLATE" > "$OUT"

echo "generate-conf: 已生成 $OUT" >&2

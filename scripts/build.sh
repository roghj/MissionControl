#!/bin/bash
# Compila o Mission Control para um firmware usando o devkitPro (devkitA64).
# Usado pelo compilar.bat (Windows) e pelo GitHub Actions. Uso, na raiz do projeto: bash scripts/build.sh <firmware>
# SRC = codigo do projeto, BUILD = pasta de trabalho sem espacos (reaproveitada), OUT = onde sai o zip
set -euo pipefail

FW="${1:?informe o firmware, ex.: 23.5.0}"
SRC="${SRC:-$PWD}"; OUT="${OUT:-$SRC/saida}"
if command -v cygpath >/dev/null; then
    WINDOWS=1; BUILD="${BUILD:-$(cygpath -u "${SYSTEMDRIVE:-C:}\\mcble\\$FW")}"
else
    WINDOWS=0; BUILD="${BUILD:-/tmp/mcble/$FW}"
fi
BASE_TAG=v0.16.2   # versao oficial em que este fork se baseia

# Bibliotecas de cada firmware. Para um firmware novo, acrescente uma linha aqui.
case "$FW" in
    23.5.0) AMS=75c688910baf76c0f5e62a3a7fe90bc0dc7f70a1; NX=b156b4774fb2df7b93402169509266da7547fc4c ;;  # Atmosphere 1.12.2
    23.6.0) AMS=6a7cd000308f1db6598363505531c480d179b184; NX=846b36ed45ee65afaafc683edc77cb115b58c689 ;;  # Atmosphere 1.12.3
    *) echo "Firmware $FW nao configurado em scripts/build.sh"; exit 2 ;;
esac

# Vale so para esta execucao, sem mexer no seu .gitconfig
export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0='*' GIT_CONFIG_KEY_1=core.autocrlf GIT_CONFIG_VALUE_1=false
JOBS="$(nproc)"
mkdir -p "$BUILD/lib" "$OUT"

# devkitPro "de mentira": aponta para o compilador instalado, mas com libnx propria.
# Assim a libnx do seu devkitPro, usada em outros projetos, nao e alterada.
REAL_DKP=/opt/devkitpro; [ -d "$REAL_DKP/devkitA64" ] || REAL_DKP="${DEVKITPRO:?devkitPro nao encontrado}"
DKP="$BUILD/dkp"; mkdir -p "$DKP" "$BUILD/bin"
for d in devkitA64 tools portlibs; do
    if [ ! -e "$DKP/$d" ]; then
        if [ "$WINDOWS" = 1 ]; then
            MSYS2_ARG_CONV_EXCL='*' cmd /c mklink /J "$(cygpath -w "$DKP")\\$d" "$(cygpath -w "$REAL_DKP/$d")" >/dev/null
        else
            ln -s "$REAL_DKP/$d" "$DKP/$d"
        fi
    fi
done
export DEVKITPRO="$DKP"
if ! command -v zip >/dev/null; then  # o MSYS2 do devkitPro nao traz zip, mas traz o bsdtar
    cat <<'EOF' > "$BUILD/bin/zip"
#!/bin/bash
[ "$1" = -r ] && shift
out="$1"; shift
args=()
for a in "$@"; do args+=("${a#./}"); done
exec bsdtar --format zip -cf "$out" "${args[@]}"
EOF
    chmod +x "$BUILD/bin/zip"; export PATH="$BUILD/bin:$PATH"
fi

get_lib() { # pasta url commit
    local d="$BUILD/lib/$1"
    [ -d "$d/.git" ] || { rm -rf "$d"; git init -q "$d"; git -C "$d" remote add origin "$2"; }
    if [ "$(git -C "$d" rev-parse -q --verify HEAD || true)" != "$3" ]; then
        echo "== Baixando $1"
        git -C "$d" fetch -q --depth 1 origin "$3"
        git -C "$d" checkout -qf FETCH_HEAD
    fi
}
get_lib Atmosphere-libs https://github.com/Atmosphere-NX/Atmosphere-libs.git "$AMS"
get_lib libnx https://github.com/switchbrew/libnx.git "$NX"

echo "== Copiando o codigo"
STAGE="$(mktemp -d)"
cp -r "$SRC/Makefile" "$SRC/mc_mitm" "$SRC/exefs_patches" "$STAGE/"
rm -rf "$STAGE/mc_mitm/build" "$STAGE/mc_mitm/out" "$STAGE/mc_mitm/source/mcmitm_version.cpp"
# O Git do Windows pode ter gravado CRLF, que quebra os Makefiles
find "$STAGE" -type f \( -name Makefile -o -name '*.mk' -o -name '*.json' -o -name '*.ini' -o -name '*.c' -o -name '*.cpp' \
    -o -name '*.h' -o -name '*.hpp' -o -name '*.inc' -o -name '*.s' \) -exec sed -i 's/\r$//' {} +
# So troca os arquivos que mudaram de verdade, para recompilar apenas o necessario
(cd "$STAGE" && find . -type f) | while IFS= read -r f; do
    if ! cmp -s "$STAGE/$f" "$BUILD/$f"; then mkdir -p "$(dirname "$BUILD/$f")"; cp "$STAGE/$f" "$BUILD/$f"; fi
done
if [ -d "$BUILD/mc_mitm/source" ]; then  # remove o que foi apagado do projeto
    (cd "$BUILD" && find mc_mitm/source exefs_patches -type f ! -name mcmitm_version.cpp) | while IFS= read -r f; do
        [ -e "$STAGE/$f" ] || rm -f "$BUILD/$f"
    done
fi
rm -rf "$STAGE"
HASH="$(git -C "$SRC" rev-parse --short HEAD 2>/dev/null || echo local)"
mkdir -p "$BUILD/.git"; touch "$BUILD/.git/HEAD" "$BUILD/.git/index"  # o Makefile so confere se existem

if [ "$(cat "$DKP/libnx.commit" 2>/dev/null || true)" != "$NX" ]; then  # reinstalar sempre obrigaria a recompilar tudo
    echo "== Compilando libnx"
    mkdir -p "$DKP/libnx"
    make -C "$BUILD/lib/libnx" -j"$JOBS" install > "$BUILD/libnx.log" 2>&1 || { tail -30 "$BUILD/libnx.log"; exit 1; }
    echo "$NX" > "$DKP/libnx.commit"
fi

echo "== Compilando Mission Control (avisos 'fatal: not a git repository' podem ser ignorados)"
make -C "$BUILD" dist -j"$JOBS" GIT_TAG="$BASE_TAG" GIT_BRANCH=ble-xbox GIT_HASH="$HASH"

test -s "$BUILD/dist/atmosphere/contents/010000000000bd00/exefs.nsp"
test -f "$BUILD/dist/atmosphere/contents/010000000000bd00/flags/boot2.flag"
ZIP="MissionControl-${BASE_TAG#v}-ble-xbox-fw$FW.zip"
cp "$BUILD"/dist/*.zip "$OUT/$ZIP"
echo "== Pronto: $ZIP"

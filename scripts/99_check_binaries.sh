#!/bin/sh
# Проверяет, что все ELF-бинарники в ROOTFS:
#  - используют интерпретатор /lib/ld-linux-armhf.so.3
#  - не требуют GLIBC новее 2.27
#  - резолвят libgcc_s.so.1 из ROOTFS/lib/
#  - не имеют битых зависимостей
# Выводит только проблемные файлы. Если проблем нет — молчит.

echo "[*] Checking binaries in ROOTFS"

ERRORS=0

find "$ROOTFS" -type f \( -perm -111 -o -name "*.so*" \) 2>/dev/null | while read f; do
    # Только ARM ELF
    if ! file "$f" 2>/dev/null | grep -q "ELF 32-bit.*ARM"; then
        continue
    fi

    ISSUES=""

    # 1) Интерпретатор (только для исполняемых)
    if file "$f" | grep -q "executable"; then
        INTERP=$(readelf -l "$f" 2>/dev/null | grep "interpreter" | sed 's/.*interpreter: //;s/]//')
        if [ -n "$INTERP" ] && [ "$INTERP" != "/lib/ld-linux-armhf.so.3" ]; then
            ISSUES="$ISSUES\n  BAD INTERP: $INTERP (ожидается /lib/ld-linux-armhf.so.3)"
        fi
        if [ -n "$INTERP" ] && [ ! -e "$ROOTFS$INTERP" ]; then
            ISSUES="$ISSUES\n  MISSING INTERP: $ROOTFS$INTERP"
        fi
    fi

    # 2) GLIBC версия
    MAXGLIBC=$(readelf --version-info "$f" 2>/dev/null | awk '/^Version needs section/ {needs=1;next} /^Version [a-z]+ section/ {needs=0} needs' | grep -o "GLIBC_[0-9.]*" | sed 's/GLIBC_//' | sort -uV | tail -1)
    if [ -n "$MAXGLIBC" ]; then
        HIGHER=$(printf "%s\n2.27\n" "$MAXGLIBC" | sort -V | tail -1)
        if [ "$HIGHER" != "2.27" ] && [ "$MAXGLIBC" != "2.27" ]; then
            ISSUES="$ISSUES\n  BAD GLIBC: требует GLIBC_$MAXGLIBC (в ROOTFS 2.27)"
        fi
    fi

    # 2.5) Проверка на скрытые символы C23 из GLIBC 2.38+
    if readelf -sW "$f" 2>/dev/null | grep -q "UND __isoc23_"; then
       ISSUES="$ISSUES\n  BAD SYMBOL: использует __isoc23_* (требует GLIBC 2.38+, в ROOTFS 2.27)"
    fi

    # 3) libgcc_s.so.1 — резолвится ли из ROOTFS/lib
    if readelf -d "$f" 2>/dev/null | grep -q "libgcc_s.so.1"; then
        LIBS=$(qemu-arm-static -L "$ROOTFS" -E LD_LIBRARY_PATH="$ROOTFS/lib:$ROOTFS/usr/lib" ldd "$f" 2>/dev/null | grep "libgcc_s")
        if [ -n "$LIBS" ]; then
            RESOLVED=$(echo "$LIBS" | awk '{print $3}')
            if [ "$RESOLVED" != "$ROOTFS/lib/libgcc_s.so.1" ]; then
                ISSUES="$ISSUES\n  BAD LIBGCC: $LIBS"
            fi
        fi
    fi

    # 4) Проверка, что все NEEDED-библиотеки находятся (кроме linux-vdso, ld-linux)
    if file "$f" | grep -q "executable"; then
        MISSING=$(qemu-arm-static -L "$ROOTFS" -E LD_LIBRARY_PATH="$ROOTFS/lib:$ROOTFS/usr/lib" ldd "$f" 2>/dev/null | grep "not found")
        if [ -n "$MISSING" ]; then
            ISSUES="$ISSUES\n  MISSING LIBS: $MISSING"
        fi
    fi

    if [ -n "$ISSUES" ]; then
        echo "--- $f"
        echo -e "$ISSUES"
        ERRORS=$((ERRORS+1))
    fi
done

if [ "$ERRORS" -eq 0 ]; then
    echo "[*] All binaries OK"
else
    echo "[!] Found $ERRORS problematic file(s)"
fi
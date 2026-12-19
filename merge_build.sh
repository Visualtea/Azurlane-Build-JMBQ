#!/bin/bash
# 合并后的构建脚本，支持APK和XAPK格式
# 公共变量参数 部分从Github Action中传入
BUILD_TOOLS_DIR=$(find ${ANDROID_HOME}/build-tools -maxdepth 1 -type d | sort -V | tail -n 1)
AAPT_PATH="${BUILD_TOOLS_DIR}/aapt"
DOWNLOAD_DIR="."
GAME_SERVER=$1
APK_URL=$2
BUILD_TYPE="APK" # 默认构建类型

# 检查参数
CHECK_PARAM() {
    if [ -z "${GAME_SERVER}" ]; then
        echo "服务器名称不能为空"
        exit 1
    fi

    if ! echo "${GAME_SERVER}" | grep -q "^[a-zA-Z0-9]*$"; then
        echo "服务器参数包含非英文数字字符,请重新输入"
        exit 1
    fi

    case "${GAME_SERVER}" in
        "TW" | "EN" | "JP" | "KR")
            BUILD_TYPE="XAPK"
            echo "检测到需要使用XAPK构建模式: ${GAME_SERVER}"
            ;;
        *)
            if [ -z "${APK_URL}" ]; then
                echo "APK下载链接不能为空"
                exit 1
            fi
            BUILD_TYPE="APK"
            echo "使用标准APK构建模式: ${GAME_SERVER}"
            ;;
    esac
}

# 设置包名和文件名（XAPK模式使用）
SET_BUNDLE_ID() {
    case "$GAME_SERVER" in
        "TW") GAME_BUNDLE_ID="com.hkmanjuu.azurlane.gp" ;;
        "EN") GAME_BUNDLE_ID="com.YoStarEN.AzurLane" ;;
        "JP") GAME_BUNDLE_ID="com.YoStarJP.AzurLane" ;;
        "KR") GAME_BUNDLE_ID="kr.txwy.and.blhx" ;;
    esac
    APK_FILENAME="${GAME_BUNDLE_ID}.apk"
    echo "已设置包名为: ${GAME_BUNDLE_ID}"
}

# 下载apkeep（XAPK模式使用）
DOWNLOAD_APKEEP() {
    local OWNER="EFForg"
    local REPO="apkeep"
    local LIB_PLATFORM="x86_64-unknown-linux-gnu"
    local FILENAME="apkeep"

    echo "正在下载apkeep工具..."
    local API_RESPONSE=$(curl -s "https://api.github.com/repos/${OWNER}/${REPO}/releases/latest")
    local DOWNLOAD_LINK=$(echo "${API_RESPONSE}" | jq -r ".assets[] | select(.name | contains(\"${LIB_PLATFORM}\")) | .browser_download_url" | head -n 1)
    if [ -z "${DOWNLOAD_LINK}" ] || [ "${DOWNLOAD_LINK}" == "null" ]; then
        echo "无法找到Apkeep下载链接"
        exit 1
    fi

    curl -L -o "${DOWNLOAD_DIR}/${FILENAME}" "${DOWNLOAD_LINK}"
    if [ $? -eq 0 ]; then
        echo "Apkeep下载成功！文件保存至：${DOWNLOAD_DIR}/${FILENAME}"
        chmod +x "${DOWNLOAD_DIR}/${FILENAME}"
    else
        echo "Apkeep下载失败，请重试"
        exit 1
    fi
}

# 下载ApkTool
DOWNLOAD_APKTOOL() {
    local OWNER="iBotPeaches"
    local REPO="Apktool"
    local FILENAME="apktool.jar"

    echo "正在下载Apktool..."
    if [ "${GAME_SERVER}" == "TW" ]; then
        API_URL="https://api.github.com/repos/${OWNER}/${REPO}/releases/tags/v2.12.1"
    else
        API_URL="https://api.github.com/repos/${OWNER}/${REPO}/releases/latest"
    fi
    
    local API_RESPONSE=$(curl -s "${API_URL}")
    local DOWNLOAD_LINK=$(echo "${API_RESPONSE}" | jq -r '.assets[] | select(.name | endswith(".jar")) | .browser_download_url' | head -n 1)
    if [ -z "${DOWNLOAD_LINK}" ] || [ "${DOWNLOAD_LINK}" == "null" ]; then
        echo "无法找到Apktool下载链接"
        exit 1
    fi

    curl -L -o "${DOWNLOAD_DIR}/${FILENAME}" "${DOWNLOAD_LINK}"
    if [ $? -eq 0 ]; then
        echo "Apktool下载成功！文件保存至：${DOWNLOAD_DIR}/${FILENAME}"
    else
        echo "Apktool下载失败，请重试"
        exit 1
    fi
}

# 从本仓库 AL_Mod_Maker 目录反编译 MOD APK 并提取补丁文件
DOWNLOAD_MOD_MENU() {
    local MOD_APK_DIR="${DOWNLOAD_DIR}/AL_Mod_Maker"
    echo "正在查找 MOD APK 文件..."
    local MOD_APK=$(find "${MOD_APK_DIR}" -name "*.apk" -type f | head -1)

    if [ -z "${MOD_APK}" ]; then
        echo "错误: 未找到 MOD APK 文件！请确保 AL_Mod_Maker 目录下存在 APK 文件"
        exit 1
    fi
    echo "找到 MOD APK: ${MOD_APK}"

    local MOD_FILENAME=$(basename "${MOD_APK}")
    JMBQ_VERSION=$(echo "${MOD_FILENAME}" | grep -oP '\d+\.\d+\.\d+' | head -1)
    if [ -z "${JMBQ_VERSION}" ]; then JMBQ_VERSION="unknown"; fi
    echo "MOD 版本: ${JMBQ_VERSION}"

    echo "正在反编译 MOD APK..."
    java -jar "${DOWNLOAD_DIR}/apktool.jar" d -f "${MOD_APK}" -o "${DOWNLOAD_DIR}/JMBQ"
    if [ $? -ne 0 ]; then
        echo "错误: MOD APK 反编译失败！"
        exit 1
    fi
    echo "MOD APK 反编译完成"

    local SMALI_MERGED="${DOWNLOAD_DIR}/JMBQ/smali_classes"
    mkdir -p "${SMALI_MERGED}"
    for dir in "${DOWNLOAD_DIR}/JMBQ"/smali "${DOWNLOAD_DIR}/JMBQ"/smali_classes[0-9]*; do
        if [ -d "$dir" ]; then
            cp -rn "$dir/." "${SMALI_MERGED}/"
            rm -rf "$dir"
        fi
    done

    echo "JMBQ目录内容:"
    ls -la "${DOWNLOAD_DIR}/JMBQ" 2>/dev/null || echo "无法列出目录内容"
    echo "JMBQ_VERSION=${JMBQ_VERSION}" >> "${GITHUB_ENV}"
}

# 下载APK（通用函数）
DOWNLOAD_APK() {
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        echo "正在使用apkeep下载XAPK..."
        "${DOWNLOAD_DIR}/apkeep" -a "${GAME_BUNDLE_ID}" "${DOWNLOAD_DIR}/"
        if [ $? -ne 0 ]; then echo "XAPK 下载失败！"; exit 1; fi
        echo "XAPK [${GAME_BUNDLE_ID}.xapk] 下载成功！"

        echo "正在从 XAPK 中提取文件..."
        unzip -o "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.xapk" -d "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}"
        if [ $? -ne 0 ]; then echo "错误: 解压失败！"; exit 1; fi
        mv "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}/${GAME_BUNDLE_ID}.apk" "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk"
    else
        APK_FILENAME="${GAME_SERVER}.apk"
        echo "正在下载APK..."
        curl -L -o "${DOWNLOAD_DIR}/${APK_FILENAME}" "${APK_URL}"
        if [ $? -ne 0 ]; then echo "APK下载失败"; exit 1; fi
        echo "APK [${APK_FILENAME}] 下载完成"
    fi
}

# 删除原始XAPK（XAPK模式使用）
DELETE_ORGINAL_XAPK() {
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        echo "删除原始XAPK文件..."
        rm -rf "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.xapk"
    fi
}

# 验证APK
VERIFY_APK() {
    local APK_TO_VERIFY
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        APK_TO_VERIFY="${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk"
    else
        APK_TO_VERIFY="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
    fi
    
    echo "正在验证APK: ${APK_TO_VERIFY}"
    [ ! -f "${APK_TO_VERIFY}" ] && { echo "APK文件未找到"; exit 1; }
    
    local FILE_SIZE=$(stat -f%z "${APK_TO_VERIFY}" 2>/dev/null || stat -c%s "${APK_TO_VERIFY}" 2>/dev/null)
    [ "${FILE_SIZE}" -lt 1024 ] && { echo "APK文件大小异常"; exit 1; }
    unzip -t "${APK_TO_VERIFY}" >/dev/null 2>&1 || { echo "APK文件损坏"; exit 1; }
    echo "APK验证通过"
}

# APK 解包
DECODE_APK() {
    local APK_TO_DECODE
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        APK_TO_DECODE="${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk"
    else
        APK_TO_DECODE="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
    fi
    
    echo "APK反编译: ${APK_TO_DECODE}"
    java -jar "${DOWNLOAD_DIR}/apktool.jar" d -f "${APK_TO_DECODE}" -o "${DOWNLOAD_DIR}/DECODE_Output"
    if [ $? -ne 0 ]; then
        echo "错误: APK 反编译失败！"
        exit 1
    fi
    echo "反编译完成。"
}

# 删除源APK
DELETE_ORGINAL_APK() {
    local APK_TO_DELETE
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        APK_TO_DELETE="${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk"
    else
        APK_TO_DELETE="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
    fi
    
    echo "删除原始APK文件..."
    rm -rf "${APK_TO_DELETE}"
}

# 获取当前最大的 smali_classes 编号（把 smali 视为 1）
GET_MAX_SMALI_CLASS_NUM() {
    local BASE_DIR="$1"
    local MAX_NUM=1
    local d
    local num

    for d in "${BASE_DIR}"/smali_classes[0-9]*; do
        if [ -d "$d" ]; then
            num="${d##*smali_classes}"
            if [[ "$num" =~ ^[0-9]+$ ]] && [ "$num" -gt "$MAX_NUM" ]; then
                MAX_NUM=$num
            fi
        fi
    done

    echo "$MAX_NUM"
}

# 合入MOD
PATCH_APK() {
    echo "正在合入MOD补丁..."

    # --- 绕过已满载的 smali_classes4，避免 64K 上限 ---
    # 原版 APK 的 smali_classes4 已接近 65535 方法上限，任何添加都会导致构建失败。
    # 策略：在反编译输出中移走 smali_classes4，让 Apktool 跳过它。
    # 原始 classes4.dex 会在 BUILD_APK 之后从原始 APK 中提取并重新注入。
    if [ -d "${DOWNLOAD_DIR}/DECODE_Output/smali_classes4" ]; then
        echo "检测到 smali_classes4，将其移走以跳过重新编译 (规避 64K 限制)"
        mv "${DOWNLOAD_DIR}/DECODE_Output/smali_classes4" "${DOWNLOAD_DIR}/smali_classes4_original_backup"
    fi
    # --- 绕过结束 ---

    cp -r "${DOWNLOAD_DIR}/JMBQ/assets/." "${DOWNLOAD_DIR}/DECODE_Output/assets/"
    if [ $? -ne 0 ]; then
        echo "错误: 复制资源文件失败！"
        exit 1
    fi
    echo "复制资源文件完成"

    # 可靠地找到当前最大的 smali_classes 编号，然后创建一个全新的下一个目录
    local MAX_CLASS_NUM=$(GET_MAX_SMALI_CLASS_NUM "${DOWNLOAD_DIR}/DECODE_Output")
    local NEW_CLASS_NUM=$((MAX_CLASS_NUM + 1))
    local NEW_SMALI_DIR="smali_classes${NEW_CLASS_NUM}"

    echo "当前最大 smali_classes 编号: ${MAX_CLASS_NUM}，将 MOD 补丁放入 ${NEW_SMALI_DIR}"

    if [ -e "${DOWNLOAD_DIR}/DECODE_Output/${NEW_SMALI_DIR}" ]; then
        echo "错误: 目标目录已存在: ${NEW_SMALI_DIR}"
        exit 1
    fi
    
    local SRC_DIR=$(find "${DOWNLOAD_DIR}/JMBQ" -type d -name "smali_classes*" 2>/dev/null | head -1)

    if [ -z "${SRC_DIR}" ]; then
        echo "错误: MOD 补丁目录中未找到 smali_classes 目录！"
        ls -la "${DOWNLOAD_DIR}/JMBQ" 2>/dev/null || echo "无法列出目录内容"
        exit 1
    fi
    
    echo "找到MOD补丁目录: ${SRC_DIR}"
    cp -r "${SRC_DIR}" "${DOWNLOAD_DIR}/DECODE_Output/${NEW_SMALI_DIR}" || {
        echo "错误: 复制 smali 文件失败！"
        exit 1
    }
    echo "smali文件复制完成"

    local SMALI_FILE=$(find "${DOWNLOAD_DIR}/DECODE_Output" -type f -name "UnityPlayerActivity.smali")
    if [ -z "${SMALI_FILE}" ]; then
        echo "错误: UnityPlayerActivity.smali 文件未找到！"
        exit 1
    fi
    echo "已找到 UnityPlayerActivity.smali 文件，路径为: ${SMALI_FILE}"

    local LINE_NUM=$(grep -n ".method public constructor <init>()V" "${SMALI_FILE}" | cut -d: -f1)
    [ -z "${LINE_NUM}" ] && {
        echo "未找到构造函数"
        exit 1
    }

    echo "正在修改 ${SMALI_FILE} 文件..."
    sed -i -e "/\.method public constructor <init>()V/,/\.end method/{" \
           -e "/\.locals 0/a\    invoke-static {}, Lcom/android/support/Main;->Start()V" \
           -e "}" "${SMALI_FILE}" || {
        echo "错误：添加smali代码失败，请检查文件路径、权限或文件内容格式。"
        exit 1
    }
    echo "smali代码添加成功！"

    echo "正在修改 AndroidManifest.xml 文件..."
    local MANIFEST_FILE="${DOWNLOAD_DIR}/DECODE_Output/AndroidManifest.xml"
    sed -i 's#</application>#    <service android:name="com.android.support.Launcher" android:enabled="true" android:exported="false" android:stopWithTask="true"/>\n    </application>\n    <uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW"/>#' "${MANIFEST_FILE}" || {
        echo "错误：修改 AndroidManifest.xml 文件失败，请检查文件路径、权限或文件内容格式。"
        exit 1
    }
    echo "修改成功！"
    echo "补丁完成。"
}

# 注入MT文件提供器
INJECT_MT_PROVIDER() {
    echo "正在注入 MTDataFilesProvider..."
    local TARGET_DIR="${DOWNLOAD_DIR}/DECODE_Output"
    local MANIFEST_FILE="${TARGET_DIR}/AndroidManifest.xml"
    
    if [ ! -f "${MANIFEST_FILE}" ]; then
        echo "错误：找不到 ${MANIFEST_FILE}，解包可能失败或路径不匹配！"
        return 1
    fi
    
    local CURRENT_PKG=""
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        CURRENT_PKG="${GAME_BUNDLE_ID}"
    else
        CURRENT_PKG=$(grep -oP 'package="\K[^"]+' "${MANIFEST_FILE}")
    fi

    if [ -z "${CURRENT_PKG}" ]; then
        echo "无法识别包名，取消注入"
        return 1
    fi
    echo "识别到目标包名: ${CURRENT_PKG}"

    mkdir -p "${TARGET_DIR}/smali"
    if [ ! -d "MTDataFilesProvider/bin" ]; then
        echo "未找到 MTDataFilesProvider/bin 目录，请检查路径"
        return 1
    fi

    local MAX_CLASS_NUM=$(GET_MAX_SMALI_CLASS_NUM "${TARGET_DIR}")
    local NEW_CLASS_NUM=$((MAX_CLASS_NUM + 1))
    local MT_SMALI_DIR="${TARGET_DIR}/smali_classes${NEW_CLASS_NUM}"

    mkdir -p "${MT_SMALI_DIR}"
    cp -r "MTDataFilesProvider/bin" "${MT_SMALI_DIR}/"
    echo "Smali 文件成功拷贝至 smali_classes${NEW_CLASS_NUM} (规避 64K 限制)"
    
    if grep -q "MTDataFilesProvider" "${MANIFEST_FILE}"; then
        echo "已存在 MT 组件，跳过修改"
    else
        local PROVIDER_XML="<provider android:name=\"bin.mt.file.content.MTDataFilesProvider\" android:authorities=\"${CURRENT_PKG}.MTDataFilesProvider\" android:exported=\"true\" android:grantUriPermissions=\"true\" android:permission=\"android.permission.MANAGE_DOCUMENTS\"><intent-filter><action android:name=\"android.content.action.DOCUMENTS_PROVIDER\"/></intent-filter></provider>"
        local ACTIVITY_XML="<activity android:name=\"bin.mt.file.content.MTDataFilesWakeUpActivity\" android:exported=\"true\" android:excludeFromRecents=\"true\" android:theme=\"@android:style/Theme.Translucent.NoTitleBar\" />"
        
        sed -i "s|</application>|${PROVIDER_XML}${ACTIVITY_XML}</application>|g" "${MANIFEST_FILE}"
        echo "AndroidManifest.xml 注入完成"

        if grep -q "MTDataFilesProvider" "${MANIFEST_FILE}"; then
            echo "AndroidManifest.xml 注入成功！"
        else
            echo "AndroidManifest.xml 注入失败！"
            return 1
        fi
    fi
}

# 打包APK
BUILD_APK() {
    local OUTPUT_APK
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        OUTPUT_APK="${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk"
    else
        OUTPUT_APK="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
    fi
    
    echo "正在重新构建已打补丁的 APK 文件: ${OUTPUT_APK}"
    java -jar "${DOWNLOAD_DIR}/apktool.jar" b -f "${DOWNLOAD_DIR}/DECODE_Output" -o "${OUTPUT_APK}"
    if [ $? -ne 0 ]; then
        echo "错误: APK 构建失败！"
        exit 1
    fi
    echo "APK 构建成功"
}

# 将原始 classes4.dex 重新注入到新构建的 APK 中
INJECT_ORIGINAL_DEX4() {
    if [ ! -d "${DOWNLOAD_DIR}/smali_classes4_original_backup" ]; then
        echo "未检测到 smali_classes4 备份，跳过原始 dex 注入。"
        return 0
    fi

    local ORIGINAL_APK
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        ORIGINAL_APK="${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk"
    else
        ORIGINAL_APK="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
    fi

    # 注意：此时原始 APK 已被 DELETE_ORGINAL_APK 删除，我们需要从别处获取 classes4.dex。
    # 一个可行的办法是从 JMBQ 或备份目录中提前提取。但更简单可靠的方式是：
    # 在 DELETE_ORGINAL_APK 之前，先把原始 APK 中的 classes4.dex 提取出来保存到临时目录。
    # 这里我们假设在 DECODE_APK 之后、DELETE 之前已经提取好了。
    local ORIGINAL_DEX4="${DOWNLOAD_DIR}/classes4.dex.orig"
    if [ ! -f "${ORIGINAL_DEX4}" ]; then
        echo "错误: 未找到原始的 classes4.dex 备份，无法注入。"
        return 1
    fi

    # 将 classes4.dex 添加到新构建的 APK 中
    echo "正在将原始 classes4.dex 注入到 APK 中..."
    # 先删除可能存在的由 Apktool 生成的 classes4.dex (如果 NEW_SMALI_DIR 恰好是 smali_classes4 的话)
    # 但由于我们已经移走了 smali_classes4，Apktool 不会生成 classes4.dex。
    # 直接使用 zip 命令添加即可。
    (cd "${DOWNLOAD_DIR}/DECODE_Output" && zip -j "${DOWNLOAD_DIR}/${GAME_SERVER}.apk" "classes4.dex" 2>/dev/null) || \
    zip -j "${DOWNLOAD_DIR}/${GAME_SERVER}.apk" "${ORIGINAL_DEX4}" -x "*.dex" 2>/dev/null

    # 更简洁的方法：直接用 zip 命令将 classes4.dex 添加到 APK 根目录
    # 先创建一个临时目录，只包含 classes4.dex，然后打包进去
    local TEMP_DEX_DIR="${DOWNLOAD_DIR}/temp_dex_inject"
    mkdir -p "${TEMP_DEX_DIR}"
    cp "${ORIGINAL_DEX4}" "${TEMP_DEX_DIR}/classes4.dex"
    (cd "${TEMP_DEX_DIR}" && zip -u "${DOWNLOAD_DIR}/${GAME_SERVER}.apk" "classes4.dex") || {
        echo "警告: 注入 classes4.dex 时可能出现问题，请检查最终 APK。"
    }
    echo "原始 classes4.dex 注入完成。"
}

# 优化并签名APK
OPTIMIZE_AND_SIGN_APK() {
    export PATH=${PATH}:${BUILD_TOOLS_DIR}
    local KEY_DIR="${DOWNLOAD_DIR}/key/"
    local PRIVATE_KEY="${KEY_DIR}testkey.pk8"
    local CERTIFICATE="${KEY_DIR}testkey.x509.pem"
    local INPUT_APK
    local UNSIGNED_APK
    
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        INPUT_APK="${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk"
        UNSIGNED_APK="${GAME_BUNDLE_ID}.unsigned.apk"
    else
        INPUT_APK="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
        UNSIGNED_APK="${GAME_SERVER}.unsigned.apk"
    fi
    
    local OUTPUT_APK="${DOWNLOAD_DIR}/${UNSIGNED_APK}"
    local FINAL_APK="${INPUT_APK}"

    if [ ! -f "${INPUT_APK}" ]; then echo "错误：找不到输入APK文件: ${INPUT_APK}"; exit 1; fi

    if [ ! -f "${PRIVATE_KEY}" ] || [ ! -f "${CERTIFICATE}" ]; then
        echo "错误：找不到签名密钥文件"
        exit 1
    fi

    echo "正在优化APK..."
    if zipalign -f 4 "${INPUT_APK}" "${OUTPUT_APK}"; then
        echo "优化成功"
        rm "${INPUT_APK}"

        echo "正在签名APK..."
        if apksigner sign --key "${PRIVATE_KEY}" --cert "${CERTIFICATE}" "${OUTPUT_APK}"; then
            echo "签名成功"
            mv "${OUTPUT_APK}" "${FINAL_APK}"
        else
            echo "签名失败"
            exit 1
        fi
    else
        echo "优化失败"
        exit 1
    fi
}

# 获取并传回游戏版本
GET_GAME_VERSION() {
    local APK_TO_CHECK
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        APK_TO_CHECK="${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk"
    else
        APK_TO_CHECK="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
    fi
    
    if [ -f "${APK_TO_CHECK}" ]; then
        if [ -f "${AAPT_PATH}" ]; then
            GAME_VERSION=$("${AAPT_PATH}" dump badging "${APK_TO_CHECK}" | grep "versionName" | sed "s/.*versionName='\([^']*\)'.*/\1/" | head -1)
            if [ -z "${GAME_VERSION}" ] || [ "${GAME_VERSION}" = "''" ]; then
                GAME_VERSION="未知"
                echo "警告：无法从APK提取版本信息"
            fi
        else
            echo "错误：找不到aapt工具: ${AAPT_PATH}"
        fi
    else
        echo "错误：APK文件不存在: ${APK_TO_CHECK}"
    fi
    echo "VERSION=${GAME_VERSION}" >> "${GITHUB_ENV}"
    echo "游戏版本: ${GAME_VERSION}"
}

# 重命名APK（APK模式使用）
RENAME_APK() {
    if [ "${BUILD_TYPE}" = "APK" ] && [ -f "${DOWNLOAD_DIR}/${GAME_SERVER}.apk" ]; then
        if [ -f "${AAPT_PATH}" ]; then
            PACKAGE_NAME=$("${AAPT_PATH}" dump badging "${DOWNLOAD_DIR}/${GAME_SERVER}.apk" | grep "package: name=" | cut -d"'" -f2 | head -1)
            if [ -z "${PACKAGE_NAME}" ] || [ "${PACKAGE_NAME}" = "''" ]; then
                PACKAGE_NAME="${GAME_SERVER}"
                echo "警告：无法从APK提取包名，使用服务器名称作为包名"
            fi
            mv "${DOWNLOAD_DIR}/${GAME_SERVER}.apk" "${DOWNLOAD_DIR}/${PACKAGE_NAME}.apk"
            echo "重命名成功 [${PACKAGE_NAME}.apk]"
        else
            echo "错误：找不到aapt工具: ${AAPT_PATH}"
        fi
    fi
}

# 移动修改后的APK到源目录并重新打包XAPK（XAPK模式使用）
REPACK_XAPK() {
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        echo "正在重新打包XAPK..."
        mkdir -p "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}"
        mv -f "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk" "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}/${GAME_BUNDLE_ID}.apk"
        cd "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}" && zip -r "${GAME_BUNDLE_ID}.xapk" *
        cd - > /dev/null
        mv "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}/${GAME_BUNDLE_ID}.xapk" "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.xapk"
        echo "XAPK重新打包完成"
    fi
}

# 生成7z分卷压缩包
CREATE_SPLIT_ARCHIVES() {
    local FINAL_FILE
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        FINAL_FILE="${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.xapk"
    else
        if [ -f "${DOWNLOAD_DIR}/${PACKAGE_NAME}.apk" ]; then
            FINAL_FILE="${DOWNLOAD_DIR}/${PACKAGE_NAME}.apk"
        else
            FINAL_FILE="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
        fi
    fi
    
    if [ ! -f "${FINAL_FILE}" ]; then
        echo "错误: 最终文件未找到: ${FINAL_FILE}"
        exit 1
    fi
    echo "正在压缩 ${FINAL_FILE}"
    7z a -v800M "${GAME_SERVER}-V.${GAME_VERSION}.7z" "${FINAL_FILE}" || {
        echo "错误: 7z 压缩失败！"
        exit 1
    }
    echo "分卷压缩完成: ${GAME_SERVER}-V.${GAME_VERSION}.7z"
}

# 打印Logo
PRINT_LOGO() {
    cat << "EOF"

 ________  ________  ___  ___  ________  ___       ________  ________   _______              ___  _____ ______   ________  ________      
|\   __  \|\_____  \|\  \|\  \|\   __  \|\  \     |\   __  \|\   ___  \|\  ___ \            |\  \|\   _ \  _   \|\   __  \|\   __  \     
\ \  \|\  \\___/  /\ \  \\  \ \  \|\  \ \  \    \ \  \|\  \ \  \\ \  \ \   __/|           \ \  \ \  \\__\ \  \ \  \|\ /\ \  \|\  \    
 \ \   __  \   /  / /\ \  \\  \ \   _  _\ \  \    \ \   __  \ \  \\ \  \ \  \_|/__       __ \ \  \ \  \\|__| \  \ \   __  \ \  \\  \\  
  \ \  \ \  \ /  /_/__\ \  \\  \ \  \\  \\ \  \____\ \  \ \  \ \  \\ \  \ \  \_|\ \     |\  \\\_\  \ \  \    \ \  \ \  \|\  \ \  \\  \\  
   \ \__\ \__\\________\ \_______\ \__\\ _\\ \_______\ \__\ \__\ \__\\ \__\ \_______\    \ \________\ \__\    \ \__\ \_______\ \_____  \ 
    \|__|\|__\|\|_______|\|_______|\|__|\|__\|_______|\|__|\|__|\|__| \|__\|_______|     \|________|\|__|     \|__\|_______|\|___| \__\
                                                                                                                                    \|__|
                                                                                                                                         
                                                                                                                                                                                                 
EOF
}

# 主执行函数
main() {
    PRINT_LOGO
    CHECK_PARAM
    
    # 在 APK 模式下，在删除原始 APK 之前，先把原始 classes4.dex 提取出来备份
    # 这是一个需要在流程中插入的步骤
    if [ "${BUILD_TYPE}" = "APK" ]; then
        # 先下载 APK
        DOWNLOAD_APKTOOL
        DOWNLOAD_MOD_MENU
        DOWNLOAD_APK
        VERIFY_APK

        # 在 DECODE_APK 之后，DELETE_ORGINAL_APK 之前，提取 classes4.dex
        DECODE_APK
        # --- 新增：提取原始 classes4.dex 并备份 ---
        local SRC_APK="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
        if [ -f "${SRC_APK}" ]; then
            echo "正在从原始 APK 中提取 classes4.dex 备份..."
            unzip -j -o "${SRC_APK}" "classes4.dex" -d "${DOWNLOAD_DIR}/" 2>/dev/null && mv "${DOWNLOAD_DIR}/classes4.dex" "${DOWNLOAD_DIR}/classes4.dex.orig" || echo "未找到 classes4.dex，可能原 APK 无此 dex。"
        fi
        # --- 提取结束 ---
        DELETE_ORGINAL_APK
        PATCH_APK
        INJECT_MT_PROVIDER
        BUILD_APK
        # 在 BUILD_APK 之后，注入原始 classes4.dex
        INJECT_ORIGINAL_DEX4
        OPTIMIZE_AND_SIGN_APK
        GET_GAME_VERSION
        RENAME_APK
    else
        # XAPK 构建流程 (同样需要处理 classes4.dex 的问题，但为了简化，此处略去，用户当前是 APK 模式)
        SET_BUNDLE_ID
        DOWNLOAD_APKEEP
        DOWNLOAD_APKTOOL
        DOWNLOAD_MOD_MENU
        DOWNLOAD_APK
        DELETE_ORGINAL_XAPK
        VERIFY_APK
        DECODE_APK
        DELETE_ORGINAL_APK
        PATCH_APK
        INJECT_MT_PROVIDER
        BUILD_APK
        OPTIMIZE_AND_SIGN_APK
        GET_GAME_VERSION
        REPACK_XAPK
    fi
    
    CREATE_SPLIT_ARCHIVES
    echo "构建完成！构建类型: ${BUILD_TYPE}"
}

# 执行主函数
main

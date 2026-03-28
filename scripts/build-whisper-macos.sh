#!/bin/bash
#
# Builds whisper.xcframework for macOS only (skips iOS/tvOS/visionOS).
# Adapted from whisper.cpp/build-xcframework.sh.
#
set -e

MACOS_MIN_OS_VERSION=13.3
BUILD_SHARED_LIBS=OFF
WHISPER_BUILD_EXAMPLES=OFF
WHISPER_BUILD_TESTS=OFF
WHISPER_BUILD_SERVER=OFF
GGML_METAL=ON
GGML_METAL_EMBED_LIBRARY=ON
GGML_BLAS_DEFAULT=ON
GGML_METAL_USE_BF16=ON
GGML_OPENMP=OFF

COMMON_C_FLAGS="-Wno-macro-redefined -Wno-shorten-64-to-32 -Wno-unused-command-line-argument -g"
COMMON_CXX_FLAGS="-Wno-macro-redefined -Wno-shorten-64-to-32 -Wno-unused-command-line-argument -g"

COMMON_CMAKE_ARGS=(
    -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED=NO
    -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGN_IDENTITY=""
    -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO
    -DCMAKE_XCODE_ATTRIBUTE_DEBUG_INFORMATION_FORMAT="dwarf-with-dsym"
    -DCMAKE_XCODE_ATTRIBUTE_GCC_GENERATE_DEBUGGING_SYMBOLS=YES
    -DCMAKE_XCODE_ATTRIBUTE_COPY_PHASE_STRIP=NO
    -DCMAKE_XCODE_ATTRIBUTE_STRIP_INSTALLED_PRODUCT=NO
    -DCMAKE_XCODE_ATTRIBUTE_DEVELOPMENT_TEAM=ggml
    -DBUILD_SHARED_LIBS=${BUILD_SHARED_LIBS}
    -DWHISPER_BUILD_EXAMPLES=${WHISPER_BUILD_EXAMPLES}
    -DWHISPER_BUILD_TESTS=${WHISPER_BUILD_TESTS}
    -DWHISPER_BUILD_SERVER=${WHISPER_BUILD_SERVER}
    -DGGML_METAL_EMBED_LIBRARY=${GGML_METAL_EMBED_LIBRARY}
    -DGGML_BLAS_DEFAULT=${GGML_BLAS_DEFAULT}
    -DGGML_METAL=${GGML_METAL}
    -DGGML_METAL_USE_BF16=${GGML_METAL_USE_BF16}
    -DGGML_NATIVE=OFF
    -DGGML_OPENMP=${GGML_OPENMP}
)

# ── helpers ────────────────────────────────────────────────────────────────────

setup_framework_structure() {
    local build_dir=$1
    local min_os_version=$2
    local framework_name="whisper"

    echo "Creating macOS framework structure for ${build_dir}"

    mkdir -p ${build_dir}/framework/${framework_name}.framework/Versions/A/Headers
    mkdir -p ${build_dir}/framework/${framework_name}.framework/Versions/A/Modules
    mkdir -p ${build_dir}/framework/${framework_name}.framework/Versions/A/Resources

    ln -sf A ${build_dir}/framework/${framework_name}.framework/Versions/Current
    ln -sf Versions/Current/Headers   ${build_dir}/framework/${framework_name}.framework/Headers
    ln -sf Versions/Current/Modules   ${build_dir}/framework/${framework_name}.framework/Modules
    ln -sf Versions/Current/Resources ${build_dir}/framework/${framework_name}.framework/Resources
    ln -sf Versions/Current/${framework_name} ${build_dir}/framework/${framework_name}.framework/${framework_name}

    local header_path=${build_dir}/framework/${framework_name}.framework/Versions/A/Headers/
    local module_path=${build_dir}/framework/${framework_name}.framework/Versions/A/Modules/

    cp include/whisper.h           ${header_path}
    cp ggml/include/ggml.h         ${header_path}
    cp ggml/include/ggml-alloc.h   ${header_path}
    cp ggml/include/ggml-backend.h ${header_path}
    cp ggml/include/ggml-metal.h   ${header_path}
    cp ggml/include/ggml-cpu.h     ${header_path}
    cp ggml/include/ggml-blas.h    ${header_path}
    cp ggml/include/gguf.h         ${header_path}

    cat > ${module_path}module.modulemap << EOF
framework module whisper {
    header "whisper.h"
    header "ggml.h"
    header "ggml-alloc.h"
    header "ggml-backend.h"
    header "ggml-metal.h"
    header "ggml-cpu.h"
    header "ggml-blas.h"
    header "gguf.h"

    link "c++"
    link framework "Accelerate"
    link framework "Metal"
    link framework "Foundation"

    export *
}
EOF

    local plist_path="${build_dir}/framework/${framework_name}.framework/Versions/A/Resources/Info.plist"
    cat > ${plist_path} << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>whisper</string>
    <key>CFBundleIdentifier</key>
    <string>org.ggml.whisper</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>whisper</string>
    <key>CFBundlePackageType</key>
    <string>FMWK</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>MinimumOSVersion</key>
    <string>${min_os_version}</string>
    <key>CFBundleSupportedPlatforms</key>
    <array>
        <string>MacOSX</string>
    </array>
    <key>DTPlatformName</key>
    <string>macosx</string>
    <key>DTSDKName</key>
    <string>macosx${min_os_version}</string>
</dict>
</plist>
EOF
}

combine_static_libraries() {
    local build_dir="$1"
    local release_dir="$2"
    local base_dir="$(pwd)"
    local framework_name="whisper"
    local output_lib="${build_dir}/framework/${framework_name}.framework/Versions/A/${framework_name}"

    local libs=(
        "${base_dir}/${build_dir}/src/${release_dir}/libwhisper.a"
        "${base_dir}/${build_dir}/ggml/src/${release_dir}/libggml.a"
        "${base_dir}/${build_dir}/ggml/src/${release_dir}/libggml-base.a"
        "${base_dir}/${build_dir}/ggml/src/${release_dir}/libggml-cpu.a"
        "${base_dir}/${build_dir}/ggml/src/ggml-metal/${release_dir}/libggml-metal.a"
        "${base_dir}/${build_dir}/ggml/src/ggml-blas/${release_dir}/libggml-blas.a"
        "${base_dir}/${build_dir}/src/${release_dir}/libwhisper.coreml.a"
    )

    local temp_dir="${base_dir}/${build_dir}/temp"
    mkdir -p "${temp_dir}"

    libtool -static -o "${temp_dir}/combined.a" "${libs[@]}" 2>/dev/null

    echo "Creating dynamic library for macOS."
    xcrun -sdk macosx clang++ -dynamiclib \
        -isysroot "$(xcrun --sdk macosx --show-sdk-path)" \
        -arch arm64 -arch x86_64 \
        -mmacosx-version-min=${MACOS_MIN_OS_VERSION} \
        -Wl,-force_load,"${temp_dir}/combined.a" \
        -framework Foundation -framework Metal -framework Accelerate -framework CoreML \
        -install_name "@rpath/whisper.framework/Versions/Current/whisper" \
        -o "${base_dir}/${output_lib}"

    echo "Generating dSYM..."
    mkdir -p "${base_dir}/${build_dir}/dSYMs"
    xcrun strip -S "${base_dir}/${output_lib}" -o "${temp_dir}/stripped_lib"
    xcrun dsymutil "${base_dir}/${output_lib}" -o "${base_dir}/${build_dir}/dSYMs/whisper.dSYM"
    mv "${temp_dir}/stripped_lib" "${base_dir}/${output_lib}"

    if [ -d "${base_dir}/${output_lib}.dSYM" ]; then
        rm -rf "${base_dir}/${output_lib}.dSYM"
    fi

    rm -rf "${temp_dir}"
}

# ── main ───────────────────────────────────────────────────────────────────────

rm -rf build-apple build-macos

echo "Building whisper.cpp for macOS..."
cmake -B build-macos -G Xcode \
    "${COMMON_CMAKE_ARGS[@]}" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=${MACOS_MIN_OS_VERSION} \
    -DCMAKE_OSX_ARCHITECTURES="arm64;x86_64" \
    -DCMAKE_C_FLAGS="${COMMON_C_FLAGS}" \
    -DCMAKE_CXX_FLAGS="${COMMON_CXX_FLAGS}" \
    -DWHISPER_COREML="ON" \
    -DWHISPER_COREML_ALLOW_FALLBACK="ON" \
    -S .
cmake --build build-macos --config Release -- -quiet

setup_framework_structure "build-macos" ${MACOS_MIN_OS_VERSION}
combine_static_libraries  "build-macos" "Release"

echo "Creating whisper.xcframework (macOS only)..."
mkdir -p build-apple
xcodebuild -create-xcframework \
    -framework "$(pwd)/build-macos/framework/whisper.framework" \
    -debug-symbols "$(pwd)/build-macos/dSYMs/whisper.dSYM" \
    -output "$(pwd)/build-apple/whisper.xcframework"

echo "Done: $(pwd)/build-apple/whisper.xcframework"

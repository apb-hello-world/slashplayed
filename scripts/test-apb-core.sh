#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
swiftc apps/client/APBMobile.swift apps/companion/Sources/UpstreamSnapshot.swift scripts/test-apb-core.swift -o build/test-apb-core
build/test-apb-core
if [[ "${1:-}" == --live ]]; then
    # Run the Foundation-only probe with the installed Swift toolchain.
    cat apps/companion/Sources/UpstreamSnapshot.swift >build/check-upstream.swift
    cat >>build/check-upstream.swift <<'SWIFT'
do {
    let result = try await UpstreamSnapshot.latest()
    print("GitHub: \(result.tag), \(result.count) newer commits")
} catch {
    print("GitHub check failed: \(error.localizedDescription)")
    exit(1)
}
SWIFT
    swift build/check-upstream.swift
fi

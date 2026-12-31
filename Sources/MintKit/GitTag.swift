import Foundation
import Version

func parseVersion(_ tag: String) -> Version? {
    let normalized = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
    guard let plusIndex = normalized.firstIndex(of: "+") else {
        return Version(normalized) ?? Version(tolerant: tag)
    }

    let versionPart = normalized[..<plusIndex]
    let metadataPart = normalized[normalized.index(after: plusIndex)...]
    let buildIdentifiers = metadataPart.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    let isValidBuildMetadata = !metadataPart.isEmpty && buildIdentifiers.allSatisfy { identifier in
        !identifier.isEmpty && identifier.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }
    guard isValidBuildMetadata, let base = Version(versionPart) ?? Version(tolerant: versionPart) else {
        return nil
    }
    return Version(base.major, base.minor, base.patch, pre: base.prereleaseIdentifiers, build: buildIdentifiers)
}

func convertTagsToVersionMap(_ tags: [String]) -> [Version: String] {
    var knownVersions: [Version: String] = [:]
    for tag in tags {
        if let version = parseVersion(tag) {
            knownVersions[version] = tag
        }
    }
    return knownVersions
}

func latestVersion(from tags: [String]) -> (version: Version, tag: String)? {
    let versions = convertTagsToVersionMap(tags)
    let stableVersions = versions.filter { $0.key.prereleaseIdentifiers.isEmpty }
    let candidates = stableVersions.isEmpty ? versions : stableVersions
    guard let latest = candidates.max(by: { $0.key < $1.key }) else {
        return nil
    }
    return (version: latest.key, tag: latest.value)
}

func latestVersionTag(from tags: [String]) -> String? {
    latestVersion(from: tags)?.tag
}

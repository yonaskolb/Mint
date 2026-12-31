import Foundation
@testable import MintKit
import PathKit
import SwiftCLI
import XCTest

final class GitTagTests: XCTestCase {

    private var tempRoot: Path!
    private var mintPath: Path!
    private var linkPath: Path!
    private var mint: Mint!

    override func setUp() {
        super.setUp()
        tempRoot = Path.temporary + "mint-gittag-tests-\(UUID().uuidString)"
        mintPath = tempRoot + "mint"
        linkPath = tempRoot + "mint-installs"
        try? tempRoot.mkpath()
        mint = Mint(
            path: mintPath,
            linkPath: linkPath,
            mintFilePath: tempRoot + "Mintfile",
            standardOut: WriteStream.null,
            standardError: WriteStream.null
        )
    }

    override func tearDown() {
        try? tempRoot.delete()
        super.tearDown()
    }

    private func createLocalGitRepo(name: String, tags: [String]) throws -> String {
        let workDir = tempRoot + "\(name)-work"
        let bareDir = tempRoot + "\(name).git"
        try workDir.mkpath()
        try bareDir.mkpath()

        _ = try Task.capture(bash: "git init --bare \"\(bareDir.string)\"")
        _ = try Task.capture(bash: "git init \"\(workDir.string)\"")
        _ = try Task.capture(bash: "git -C \"\(workDir.string)\" config user.email \"test@example.com\"")
        _ = try Task.capture(bash: "git -C \"\(workDir.string)\" config user.name \"Test User\"")
        try (workDir + "README.md").write("test\n")
        _ = try Task.capture(bash: "git -C \"\(workDir.string)\" add README.md")
        _ = try Task.capture(bash: "git -C \"\(workDir.string)\" commit -m \"Initial commit\"")

        for tag in tags {
            _ = try Task.capture(bash: "git -C \"\(workDir.string)\" tag \"\(tag)\"")
        }

        _ = try Task.capture(bash: "git -C \"\(workDir.string)\" remote add origin \"\(bareDir.string)\"")
        if !tags.isEmpty {
            _ = try Task.capture(bash: "git -C \"\(workDir.string)\" push origin --tags")
        }

        return "file://\(bareDir.string)"
    }

    // MARK: - Unit Tests for latestVersionTag

    func testLatestVersionTagPrefersStableOverPrerelease() {
        XCTAssertEqual(latestVersionTag(from: ["0.63.2", "0.64.0-rc.1"]), "0.63.2")
    }

    func testLatestVersionTagPreservesVPrefix() {
        XCTAssertEqual(latestVersionTag(from: ["v0.63.2", "v0.64.0-rc.1"]), "v0.63.2")
    }

    func testLatestVersionTagMixedPrereleasesAndStables() {
        let tags = ["0.63.2-beta.1", "0.63.2", "0.64.0-alpha.1", "0.64.0-rc.1", "0.64.0-rc.2"]
        XCTAssertEqual(latestVersionTag(from: tags), "0.63.2")
    }

    func testLatestVersionTagStableSupersedesOwnRC() {
        XCTAssertEqual(latestVersionTag(from: ["0.64.0-rc.1", "0.64.0"]), "0.64.0")
    }

    func testLatestVersionTagFallsBackToPrereleaseWhenNoStableExists() {
        let tags = ["0.1.0-alpha.1", "0.1.0-beta.2", "0.2.0-rc.1"]
        XCTAssertEqual(latestVersionTag(from: tags), "0.2.0-rc.1")
    }

    func testLatestVersionTagHandlesBuildMetadata() {
        XCTAssertEqual(latestVersionTag(from: ["1.0.0+build.1", "1.1.0-rc.1+build.2"]), "1.0.0+build.1")
        XCTAssertEqual(latestVersionTag(from: ["1.0.0+build-1", "1.1.0-rc.1+build-2"]), "1.0.0+build-1")
        XCTAssertEqual(latestVersionTag(from: ["2.0.0+2026-01-01", "2.1.0-rc.1"]), "2.0.0+2026-01-01")
        XCTAssertEqual(latestVersionTag(from: ["v2.0.0+2026-01-01", "v2.1.0-rc.1"]), "v2.0.0+2026-01-01")
        XCTAssertEqual(latestVersionTag(from: ["1.0+build-1", "1.1.0-rc.1"]), "1.0+build-1")
        XCTAssertEqual(latestVersionTag(from: ["foo+bar-baz", "0.63.2"]), "0.63.2")
        XCTAssertNil(parseVersion("1.0.0+invalid!"))
        XCTAssertNil(parseVersion("foo+bar-baz"))
        XCTAssertEqual(parseVersion("1.0.0+build-1")?.prereleaseIdentifiers, [])
        XCTAssertEqual(parseVersion("1.1.0-rc.1+build-2")?.prereleaseIdentifiers, ["rc", "1"])
    }

    func testLatestVersionTagIgnoresNonSemverTags() {
        let tags = ["latest", "foo", "0.63.2", "0.64.0-rc.1"]
        XCTAssertEqual(latestVersionTag(from: tags), "0.63.2")
    }

    func testLatestVersionTagReturnsNilForNonSemverOrEmptyTags() {
        XCTAssertNil(latestVersionTag(from: ["latest", "foo", "bar"]))
        XCTAssertNil(latestVersionTag(from: []))
    }

    // MARK: - Local Git Integration Tests (Mint.resolvePackage online path)

    func testResolvePackagePrefersStableOverPrerelease() throws {
        let repoURL = try createLocalGitRepo(name: "swiftlint-repro", tags: ["0.63.2", "0.64.0-rc.1"])
        let package = PackageReference(repo: repoURL)

        let resolvedRemotely = try mint.resolvePackage(package)

        XCTAssertTrue(resolvedRemotely)
        XCTAssertEqual(package.version, "0.63.2")
    }

    func testResolvePackageFallsBackToPrereleaseOnlyRepo() throws {
        let repoURL = try createLocalGitRepo(name: "prerelease-only", tags: ["0.1.0-alpha.1", "0.2.0-rc.1"])
        let package = PackageReference(repo: repoURL)

        let resolvedRemotely = try mint.resolvePackage(package)

        XCTAssertTrue(resolvedRemotely)
        XCTAssertEqual(package.version, "0.2.0-rc.1")
    }

    func testResolvePackageFallsBackToMasterWhenNoSemverTagsExist() throws {
        let repoURL = try createLocalGitRepo(name: "non-semver", tags: ["latest", "nightly"])
        let package = PackageReference(repo: repoURL)

        let resolvedRemotely = try mint.resolvePackage(package)

        XCTAssertTrue(resolvedRemotely)
        XCTAssertEqual(package.version, "master")
    }

    func testResolvePackagePreservesExplicitPrereleasePin() throws {
        let repoURL = try createLocalGitRepo(name: "pinned-rc", tags: ["0.63.2", "0.64.0-rc.1"])
        let package = PackageReference(repo: repoURL, version: "0.64.0-rc.1")

        let resolvedRemotely = try mint.resolvePackage(package)

        XCTAssertFalse(resolvedRemotely)
        XCTAssertEqual(package.version, "0.64.0-rc.1")
    }

    // MARK: - Offline Fallback Integration Tests

    func testResolvePackageOfflineFallbackPrefersStableOverPrerelease() throws {
        let unreachableRepo = "file://\(tempRoot.string)/does-not-exist-stable.git"
        let package = PackageReference(repo: unreachableRepo)
        let packageDir = mint.packagesPath + package.repoPath
        let buildDir = packageDir + "build"

        for version in ["0.63.2", "0.64.0-rc.1"] {
            let versionDir = buildDir + version
            try versionDir.mkpath()
            try (versionDir + "tool").write("")
        }
        try mint.addPackage(git: package.gitPath, path: packageDir)

        let resolvedRemotely = try mint.resolvePackage(package)

        XCTAssertTrue(resolvedRemotely)
        XCTAssertEqual(package.version, "0.63.2")
    }

    func testResolvePackageOfflineFallbackUsesPrereleaseWhenNoStableInstalled() throws {
        let unreachableRepo = "file://\(tempRoot.string)/does-not-exist-pre.git"
        let package = PackageReference(repo: unreachableRepo)
        let packageDir = mint.packagesPath + package.repoPath
        let buildDir = packageDir + "build"

        for version in ["0.1.0-alpha.1", "0.2.0-rc.1"] {
            let versionDir = buildDir + version
            try versionDir.mkpath()
            try (versionDir + "tool").write("")
        }
        try mint.addPackage(git: package.gitPath, path: packageDir)

        let resolvedRemotely = try mint.resolvePackage(package)

        XCTAssertTrue(resolvedRemotely)
        XCTAssertEqual(package.version, "0.2.0-rc.1")
    }

    func testResolvePackageOfflineFallbackPreservesVPrefix() throws {
        let unreachableRepo = "file://\(tempRoot.string)/does-not-exist-vprefix.git"
        let package = PackageReference(repo: unreachableRepo)
        let packageDir = mint.packagesPath + package.repoPath
        let buildDir = packageDir + "build"

        for version in ["v0.63.2", "v0.64.0-rc.1"] {
            let versionDir = buildDir + version
            try versionDir.mkpath()
            try (versionDir + "tool").write("")
        }
        try mint.addPackage(git: package.gitPath, path: packageDir)

        let resolvedRemotely = try mint.resolvePackage(package)

        XCTAssertTrue(resolvedRemotely)
        XCTAssertEqual(package.version, "v0.63.2")
    }

    // MARK: - Outdated Command Integration Test

    func testOutdatedIgnoresPrereleaseWhenStableIsLatest() throws {
        let repoURL = try createLocalGitRepo(name: "outdated-repo", tags: ["0.63.2", "0.64.0-rc.1"])
        let mintfilePath = tempRoot + "Mintfile"
        try mintfilePath.write("\(repoURL)@0.63.2\n")

        let stdout = CaptureStream()
        let testMint = Mint(
            path: mintPath,
            linkPath: linkPath,
            mintFilePath: mintfilePath,
            standardOut: stdout,
            standardError: WriteStream.null
        )

        try testMint.outdated()
        stdout.closeWrite()
        let output = stdout.readAll()

        XCTAssertFalse(output.contains("outdated"))
        XCTAssertTrue(output.contains("up to date"))
    }
}

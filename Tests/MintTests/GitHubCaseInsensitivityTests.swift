@testable import MintKit
import PathKit
import SwiftCLI
import XCTest

class GitHubCaseInsensitivityTests: XCTestCase {
    var tempDir: Path!
    var mint: Mint!

    override func setUp() {
        super.setUp()
        tempDir = Path.temporary + "mint-case-tests-\(UUID().uuidString)"
        try? tempDir.mkpath()
        mint = Mint(
            path: tempDir + "mint",
            linkPath: tempDir + "mint-installs",
            standardOut: WriteStream.null,
            standardError: WriteStream.null
        )
        try? mint.path.mkpath()
    }

    override func tearDown() {
        if let tempDir = tempDir {
            try? tempDir.delete()
        }
        super.tearDown()
    }

    private func createFakeInstalledPackage(dirName: String, version: String, executableName: String) throws {
        let versionDir = mint.packagesPath + dirName + "build" + version
        try versionDir.mkpath()
        let execPath = versionDir + executableName
        try execPath.write("#!/bin/sh\necho \(version)\n")
    }

    func testGetGitReposDeduplicatesCaseVariantGitHubURLs() throws {
        try createFakeInstalledPackage(
            dirName: "github.com_nicklockwood_SwiftFormat",
            version: "0.50.0",
            executableName: "swiftformat"
        )
        let metadata = Mint.Metadata(packages: [
            "https://github.com/nicklockwood/SwiftFormat.git": "github.com_nicklockwood_SwiftFormat",
            "https://github.com/nicklockwood/swiftformat.git": "github.com_nicklockwood_swiftformat",
        ])
        try mint.writeMetadata(metadata)

        let repos = try mint.getGitRepos(name: "swiftformat")
        XCTAssertEqual(repos, ["https://github.com/nicklockwood/SwiftFormat.git"])
    }

    func testAddPackageDeduplicatesCaseVariantGitHubURLs() throws {
        try mint.addPackage(
            git: "https://github.com/nicklockwood/SwiftFormat.git",
            path: mint.packagesPath + "github.com_nicklockwood_SwiftFormat"
        )
        try mint.addPackage(
            git: "https://github.com/nicklockwood/swiftformat.git",
            path: mint.packagesPath + "github.com_nicklockwood_swiftformat"
        )
        try mint.addPackage(
            git: "https://GITHUB.COM/NickLockwood/SwiftFormat.git",
            path: mint.packagesPath + "GITHUB.COM_NickLockwood_SwiftFormat"
        )

        let metadata = try mint.readMetadata()
        XCTAssertEqual(metadata.packages.count, 1)

        try mint.addPackage(
            git: "git@github.com:nicklockwood/SwiftFormat.git",
            path: mint.packagesPath + "git_github.com_nicklockwood_SwiftFormat"
        )
        try mint.addPackage(
            git: "git@GITHUB.COM:nicklockwood/swiftformat.git",
            path: mint.packagesPath + "git_GITHUB.COM_nicklockwood_swiftformat"
        )

        let metadataAfterSSH = try mint.readMetadata()
        XCTAssertEqual(metadataAfterSSH.packages.count, 2)

        try mint.addPackage(
            git: "ssh://git@github.com/nicklockwood/SwiftFormat.git",
            path: mint.packagesPath + "git_github.com_nicklockwood_SwiftFormat"
        )
        try mint.addPackage(
            git: "ssh://git@github.com/nicklockwood/swiftformat.git",
            path: mint.packagesPath + "git_github.com_nicklockwood_swiftformat"
        )

        let metadataAfterSSHURL = try mint.readMetadata()
        XCTAssertEqual(metadataAfterSSHURL.packages.count, 3)
    }

    func testNonGitHubURLsRemainCaseSensitive() throws {
        let nonGitHubRepos = [
            ("https://gitlab.com/org/MyTool.git", "gitlab.com_org_MyTool"),
            ("https://gitlab.com/org/mytool.git", "gitlab.com_org_mytool"),
            ("https://example.com/Team/Repo.git", "example.com_Team_Repo"),
            ("https://example.com/team/repo.git", "example.com_team_repo"),
            ("https://github.com.example.com/org/MyTool.git", "github.com.example.com_org_MyTool"),
            ("https://github.com.example.com/org/mytool.git", "github.com.example.com_org_mytool"),
        ]

        for (git, dir) in nonGitHubRepos {
            try mint.addPackage(git: git, path: mint.packagesPath + dir)
        }

        let metadata = try mint.readMetadata()
        XCTAssertEqual(metadata.packages.count, 6)

        let myToolRepos = try mint.getGitRepos(name: "mytool")
        XCTAssertEqual(myToolRepos.count, 4)

        let exampleRepos = try mint.getGitRepos(name: "repo")
        XCTAssertEqual(exampleRepos.count, 2)
    }

    func testDistinctGitHubReposWithSameNameAreNotCollapsed() throws {
        try mint.addPackage(
            git: "https://github.com/nicklockwood/SwiftFormat.git",
            path: mint.packagesPath + "github.com_nicklockwood_SwiftFormat"
        )
        try mint.addPackage(
            git: "https://github.com/otheruser/SwiftFormat.git",
            path: mint.packagesPath + "github.com_otheruser_SwiftFormat"
        )

        let repos = try mint.getGitRepos(name: "swiftformat")
        XCTAssertEqual(repos.count, 2)
        XCTAssertEqual(
            Set(repos),
            Set([
                "https://github.com/nicklockwood/SwiftFormat.git",
                "https://github.com/otheruser/SwiftFormat.git",
            ])
        )
    }

    func testResolvePackageReusesExistingCaseVariantGitHubRepo() throws {
        try createFakeInstalledPackage(
            dirName: "github.com_nicklockwood_SwiftFormat",
            version: "0.50.0",
            executableName: "swiftformat"
        )
        try mint.addPackage(
            git: "https://github.com/nicklockwood/SwiftFormat.git",
            path: mint.packagesPath + "github.com_nicklockwood_SwiftFormat"
        )

        let package = PackageReference(repo: "nicklockwood/swiftformat", version: "0.50.0")
        let packagePath = mint.makePackagePath(for: package)
        XCTAssertEqual(
            packagePath.packagePath,
            mint.packagesPath + "github.com_nicklockwood_SwiftFormat"
        )
        XCTAssertTrue(packagePath.installPath.exists)

        let execPath = try mint.getExecutablePath(
            package: PackageReference(repo: "nicklockwood/swiftformat", version: "0.50.0"),
            executable: nil
        )
        XCTAssertEqual(
            execPath,
            mint.packagesPath + "github.com_nicklockwood_SwiftFormat" + "build" + "0.50.0" + "swiftformat"
        )
    }

    func testUninstallCleansUpLegacyDuplicateGitHubMetadata() throws {
        try createFakeInstalledPackage(
            dirName: "github.com_nicklockwood_SwiftFormat",
            version: "0.50.0",
            executableName: "swiftformat"
        )
        let metadata = Mint.Metadata(packages: [
            "https://github.com/nicklockwood/SwiftFormat.git": "github.com_nicklockwood_SwiftFormat",
            "https://github.com/nicklockwood/swiftformat.git": "github.com_nicklockwood_swiftformat",
        ])
        try mint.writeMetadata(metadata)

        try mint.uninstall(name: "swiftformat")

        let updatedMetadata = try mint.readMetadata()
        XCTAssertTrue(updatedMetadata.packages.isEmpty)
        XCTAssertFalse((mint.packagesPath + "github.com_nicklockwood_SwiftFormat").exists)
    }

    func testCacheHandlesLegacyDuplicateGitHubMetadataPointingToSameDir() throws {
        try createFakeInstalledPackage(
            dirName: "github.com_nicklockwood_SwiftFormat",
            version: "0.50.0",
            executableName: "swiftformat"
        )
        let metadata = Mint.Metadata(packages: [
            "https://github.com/nicklockwood/SwiftFormat.git": "github.com_nicklockwood_SwiftFormat",
            "https://github.com/nicklockwood/swiftformat.git": "github.com_nicklockwood_SwiftFormat",
        ])
        try mint.writeMetadata(metadata)

        let packages = try mint.listPackages()
        XCTAssertEqual(packages.count, 1)
        XCTAssertEqual(packages["https://github.com/nicklockwood/SwiftFormat.git"], ["0.50.0"])
    }

    func testCacheMatchesLegacyGitHubMetadataWithDifferentDirCasing() throws {
        try createFakeInstalledPackage(
            dirName: "github.com_nicklockwood_SwiftFormat",
            version: "0.50.0",
            executableName: "swiftformat"
        )
        let metadata = Mint.Metadata(packages: [
            "https://github.com/nicklockwood/swiftformat.git": "github.com_nicklockwood_swiftformat",
        ])
        try mint.writeMetadata(metadata)

        let packages = try mint.listPackages()
        XCTAssertEqual(packages.count, 1)
        XCTAssertEqual(packages["https://github.com/nicklockwood/swiftformat.git"], ["0.50.0"])
    }

    func testIsGitHubURLAndGitPath() {
        XCTAssertTrue(PackageReference.isGitHubURL("https://github.com/nicklockwood/SwiftFormat.git"))
        XCTAssertTrue(PackageReference.isGitHubURL("https://GITHUB.COM/NickLockwood/SwiftFormat.git"))
        XCTAssertTrue(PackageReference.isGitHubURL("http://github.com/nicklockwood/SwiftFormat.git"))
        XCTAssertTrue(PackageReference.isGitHubURL("git@github.com:nicklockwood/SwiftFormat.git"))
        XCTAssertTrue(PackageReference.isGitHubURL("git@GITHUB.COM:nicklockwood/SwiftFormat.git"))
        XCTAssertTrue(PackageReference.isGitHubURL("ssh://git@github.com/nicklockwood/SwiftFormat.git"))

        XCTAssertFalse(PackageReference.isGitHubURL("https://gitlab.com/org/MyTool.git"))
        XCTAssertFalse(PackageReference.isGitHubURL("https://github.com.example.com/org/MyTool.git"))
        XCTAssertFalse(PackageReference.isGitHubURL("https://mygithub.com/org/MyTool.git"))
        XCTAssertFalse(PackageReference.isGitHubURL("git@gitlab.com:org/MyTool.git"))
        XCTAssertFalse(PackageReference.isGitHubURL("git@github.com.example.com:org/MyTool.git"))

        XCTAssertEqual(
            PackageReference(repo: "GitHub.com/nicklockwood/SwiftFormat").gitPath,
            "https://GitHub.com/nicklockwood/SwiftFormat.git"
        )
        XCTAssertEqual(
            PackageReference(repo: "mygithub.com/org/MyTool").gitPath,
            "https://mygithub.com/org/MyTool"
        )
    }
}

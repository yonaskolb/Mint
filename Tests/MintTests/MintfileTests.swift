import Foundation
@testable import MintCLI
@testable import MintKit
import PathKit
import SwiftCLI
import XCTest

class MintfileTests: XCTestCase {

    func testMintfileFromString() {
        let contents = """
        # Swifttools
        yonaskolb/xcodegen@1.8.0
        realm/SwiftLint@0.25.0 # Linting Tool
        """

        let mintfile = Mintfile(string: contents)

        XCTAssertEqual(
            mintfile.packages,
            [
                PackageReference(repo: "yonaskolb/xcodegen", version: "1.8.0"),
                PackageReference(repo: "realm/SwiftLint", version: "0.25.0"),
            ]
        )

        let expectedPackage = PackageReference(repo: "realm/SwiftLint", version: "0.25.0")
        XCTAssertEqual(mintfile.package(for: "realm/SwiftLint"), expectedPackage)
        XCTAssertEqual(mintfile.package(for: "SwiftLint"), expectedPackage)
        XCTAssertEqual(mintfile.package(for: "realm/swiftLint"), expectedPackage)
        XCTAssertEqual(mintfile.package(for: "swiftLint"), expectedPackage)
        XCTAssertEqual(mintfile.package(for: "another/Repo"), nil)
    }

    func testMintfileFromFile() throws {

        let mintfile = try Mintfile(path: mintFileFixture)

        XCTAssertEqual(
            mintfile.packages,
            [
                PackageReference(repo: "yonaskolb/SimplePackage", version: "4.0.0"),
                PackageReference(repo: "yonaskolb/Mint", version: "0.9.1"),
            ]
        )

        let expectedPackage = PackageReference(repo: "yonaskolb/SimplePackage", version: "4.0.0")
        XCTAssertEqual(mintfile.package(for: "yonaskolb/SimplePackage"), expectedPackage)
        XCTAssertEqual(mintfile.package(for: "SimplePackage"), expectedPackage)
        XCTAssertEqual(mintfile.package(for: "yonaskolb/Simplepackage"), expectedPackage)
        XCTAssertEqual(mintfile.package(for: "simplepackage"), expectedPackage)
        XCTAssertEqual(mintfile.package(for: "another/Repo"), nil)
    }

    func testMintfileMissingAndDirectory() throws {
        let tempDir = Path.temporary + "mint-mintfile-tests-\(UUID().uuidString)"
        try tempDir.mkpath()
        defer { try? tempDir.delete() }

        let missingPath = tempDir + "NonExistentMintfile"
        expectError(MintError.mintfileNotFound(missingPath.string)) {
            _ = try Mintfile(path: missingPath)
        }

        expectError(MintError.mintfileNotFound(tempDir.string)) {
            _ = try Mintfile(path: tempDir)
        }
    }

    func testExplicitMissingMintfileFailsInMintKit() throws {
        let tempDir = Path.temporary + "mint-explicit-tests-\(UUID().uuidString)"
        try tempDir.mkpath()
        defer { try? tempDir.delete() }

        let mint = Mint(
            path: tempDir + "mint",
            linkPath: tempDir + "mint-bin",
            standardOut: WriteStream.null,
            standardError: WriteStream.null
        )
        let missingPath = tempDir + "MissingMintfile"
        let package = PackageReference(repo: "yonaskolb/SimplePackage", version: "4.0.0")

        mint.mintFilePath = missingPath
        mint.isMintFileExplicit = true

        expectError(MintError.mintfileNotFound(missingPath.string)) {
            try mint.run(package: package, noInstall: true)
        }
        expectError(MintError.mintfileNotFound(missingPath.string)) {
            try mint.install(package: package, noInstall: true)
        }
        expectError(MintError.mintfileNotFound(missingPath.string)) {
            _ = try mint.getExecutablePath(package: package, executable: nil)
        }

        // Directory passed as explicit Mintfile should also fail cleanly
        mint.mintFilePath = tempDir
        expectError(MintError.mintfileNotFound(tempDir.string)) {
            try mint.run(package: package, noInstall: true)
        }

        // Implicit missing Mintfile preserves existing behavior (no mintfileNotFound error)
        mint.mintFilePath = missingPath
        mint.isMintFileExplicit = false
        expectError(MintError.packageNotInstalled(package)) {
            try mint.run(package: package, noInstall: true)
        }
    }

    func testCLIExplicitMintfileBehavior() throws {
        let tempDir = Path.temporary + "mint-cli-tests-\(UUID().uuidString)"
        let mintPath = tempDir + "mint"
        let linkPath = tempDir + "mint-bin"
        let emptyWorkDir = tempDir + "empty"
        try emptyWorkDir.mkpath()
        defer { try? tempDir.delete() }

        // Seed a fake installed executable offline so `which` succeeds when Mintfile check passes
        let package = PackageReference(repo: "yonaskolb/SimplePackage", version: "4.0.0")
        let packagePath = PackagePath(path: mintPath + "packages", package: package, executable: "simplepackage")
        try packagePath.installPath.mkpath()
        try packagePath.executablePath.write("#!/bin/sh\necho 4.0.0\n")
        let metadata = Mint.Metadata(packages: [package.gitPath: packagePath.packagePath.lastComponent])
        try (mintPath + "metadata.json").write(try JSONEncoder().encode(metadata))

        let validMintfile = tempDir + "CustomMintfile"
        try validMintfile.write("yonaskolb/SimplePackage@4.0.0\n")

        let previousCWD = FileManager.default.currentDirectoryPath
        XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(emptyWorkDir.string))
        defer { _ = FileManager.default.changeCurrentDirectoryPath(previousCWD) }

        func runCLI(_ arguments: [String]) -> (status: Int32, mint: Mint) {
            let mintCLI = MintCLI()
            mintCLI.mint.path = mintPath.absolute()
            mintCLI.mint.linkPath = linkPath.absolute()
            mintCLI.mint.standardOut = WriteStream.null
            mintCLI.mint.standardError = WriteStream.null
            let status = mintCLI.cli.go(with: arguments)
            return (status, mintCLI.mint)
        }

        // Omitting -m in empty dir still works for which & list
        let implicitWhich = runCLI(["which", "yonaskolb/SimplePackage@4.0.0"])
        XCTAssertEqual(implicitWhich.status, 0)
        XCTAssertFalse(implicitWhich.mint.isMintFileExplicit)

        let listResult = runCLI(["list"])
        XCTAssertEqual(listResult.status, 0)

        // Omitting -m in empty dir still fails for bootstrap
        let bootstrapResult = runCLI(["bootstrap"])
        XCTAssertNotEqual(bootstrapResult.status, 0)

        // Explicit missing custom Mintfile fails for which, run, install
        let missingCustom = (tempDir + "NonExistentMintfile").string
        let whichMissing = runCLI(["which", "-m", missingCustom, "yonaskolb/SimplePackage@4.0.0"])
        XCTAssertNotEqual(whichMissing.status, 0)
        XCTAssertTrue(whichMissing.mint.isMintFileExplicit)

        let whichMissingLong = runCLI(["which", "--mintfile=\(missingCustom)", "yonaskolb/SimplePackage@4.0.0"])
        XCTAssertNotEqual(whichMissingLong.status, 0)

        let runMissing = runCLI(["run", "--no-install", "-m", missingCustom, "yonaskolb/SimplePackage@4.0.0"])
        XCTAssertNotEqual(runMissing.status, 0)

        let installMissing = runCLI(["install", "-m", missingCustom, "yonaskolb/SimplePackage@4.0.0"])
        XCTAssertNotEqual(installMissing.status, 0)

        // Explicit default filename `-m Mintfile` when ./Mintfile does not exist MUST fail
        let whichExplicitDefault = runCLI(["which", "-m", "Mintfile", "yonaskolb/SimplePackage@4.0.0"])
        XCTAssertNotEqual(whichExplicitDefault.status, 0)
        XCTAssertTrue(whichExplicitDefault.mint.isMintFileExplicit)

        // Explicit directory path MUST fail
        let whichDir = runCLI(["which", "-m", emptyWorkDir.string, "yonaskolb/SimplePackage@4.0.0"])
        XCTAssertNotEqual(whichDir.status, 0)

        // Explicit existing Mintfile MUST succeed and resolve package from Mintfile
        let whichExisting = runCLI(["which", "-m", validMintfile.string, "SimplePackage"])
        XCTAssertEqual(whichExisting.status, 0)
        XCTAssertTrue(whichExisting.mint.isMintFileExplicit)
    }
}

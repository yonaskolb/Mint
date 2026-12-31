import Foundation
import PathKit

public class PackageReference {
    public var repo: String
    public var version: String

    public init(repo: String, version: String = "") {
        self.repo = repo
        self.version = version
    }

    public convenience init(package: String) {
        let packageParts = package.components(separatedBy: "@")
            .map { $0.trimmingCharacters(in: .whitespaces) }

        let repo: String
        let version: String
        if packageParts.count == 3 {
            repo = [packageParts[0], packageParts[1]].joined(separator: "@")
            version = packageParts[2]
        } else if packageParts.count == 2 {
            if packageParts[1].contains(":") {
                repo = [packageParts[0], packageParts[1]].joined(separator: "@")
                version = ""
            } else if packageParts[0].contains("ssh://") {
                repo = [packageParts[0], packageParts[1]].joined(separator: "@")
                version = ""
            } else {
                repo = packageParts[0]
                version = packageParts[1]
            }
        } else {
            repo = package
            version = ""
        }
        self.init(repo: repo, version: version)
    }

    public var namedVersion: String {
        "\(name) \(version)"
    }

    public var name: String {
        repo.components(separatedBy: "/").last!.replacingOccurrences(of: ".git", with: "")
    }

    public var gitPath: String {
        if let url = URL(string: repo), url.scheme != nil {
            return url.absoluteString
        } else {
            if repo.contains("@") {
                return repo
            } else if repo.components(separatedBy: "/").first?.lowercased() == "github.com" {
                return "https://\(repo).git"
            } else if repo.components(separatedBy: "/").first!.contains(".") {
                return "https://\(repo)"
            } else {
                return "https://github.com/\(repo).git"
            }
        }
    }

    static func isGitHubURL(_ gitURL: String) -> Bool {
        if gitURL.contains("://"), let host = URL(string: gitURL)?.host {
            return host.lowercased() == "github.com"
        }
        if let colonIndex = gitURL.firstIndex(of: ":"), !gitURL.contains("://") {
            let hostPart = gitURL[..<colonIndex]
            let host = hostPart.split(separator: "@", maxSplits: 1).last.map(String.init) ?? String(hostPart)
            return host.lowercased() == "github.com"
        }
        return false
    }

    static func normalizedGitKey(_ gitURL: String) -> String {
        isGitHubURL(gitURL) ? gitURL.lowercased() : gitURL
    }

    static func gitURLsMatch(_ lhs: String, _ rhs: String) -> Bool {
        normalizedGitKey(lhs) == normalizedGitKey(rhs)
    }

    public var versionCouldBeSHA: Bool {
        switch version {
        case "master", "develop":
            return false
        default:
            let characterSet = CharacterSet.letters.union(.decimalDigits)
            if version.rangeOfCharacter(from: characterSet.inverted) != nil {
                return false
            }
            return true
        }
    }

    var repoPath: String {
        gitPath
            .components(separatedBy: "://").last!
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ".git", with: "")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "@", with: "_")
    }
}

extension PackageReference: Equatable {
    public static func == (lhs: PackageReference, rhs: PackageReference) -> Bool {
        lhs.repo == rhs.repo && lhs.version == rhs.version
    }
}

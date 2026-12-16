import Foundation

struct ProjectEntry: Identifiable {
    let url: URL
    let directory: Bool
    var id: URL { url }

    static func list(_ directory: URL, showHidden: Bool) throws -> [ProjectEntry] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys),
            options: showHidden ? [] : [.skipsHiddenFiles])
        return urls.map { url in
            let info = try? url.resourceValues(forKeys: keys)
            return ProjectEntry(url: url, directory: info?.isDirectory == true && info?.isSymbolicLink != true)
        }.sorted {
            if $0.directory != $1.directory { return $0.directory }
            return $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending
        }
    }
}

import Foundation

enum SecureFiles {
    /// 파일과 모든 상위 폴더가 owner 소유이고 다른 사용자가 바꿀 수 없으며 심볼릭 링크가 아닌지 확인한다.
    static func isProtected(_ path: String, owner: uid_t = 0, root: String = "/") -> Bool {
        guard path.hasPrefix("/"), !path.contains("/../"), !path.contains("//") else { return false }
        var current = path
        while true {
            var st = stat()
            guard lstat(current, &st) == 0, st.st_uid == owner else { return false }
            let kind = st.st_mode & S_IFMT
            guard kind == (current == path ? kind : S_IFDIR), kind == S_IFREG || kind == S_IFDIR else { return false }
            guard st.st_mode & (S_IWGRP | S_IWOTH) == 0 || (kind == S_IFDIR && st.st_mode & S_ISVTX != 0) else { return false }
            if current == root || current == "/" { return true }
            current = (current as NSString).deletingLastPathComponent
        }
    }
}

/// 설치할 때 root가 적어 두는, 도우미를 쓸 수 있는 앱과 사용자.
struct AllowedClient: Codable, Equatable {
    let cdhash: String
    let uid: uid_t

    init?(data: Data) {
        guard let c = try? JSONDecoder().decode(Self.self, from: data), c.uid >= 500,
              c.cdhash.utf8.count == 40, c.cdhash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { return nil }
        self = c
    }
    var requirement: String { "cdhash H\"\(cdhash)\"" }
}

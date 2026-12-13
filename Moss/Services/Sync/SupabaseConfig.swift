import Foundation

/// Backend settings, read from `Supabase.plist` in the app bundle (git-ignored; see
/// `supabase/Supabase.example.plist`). Without it the app runs local-only.
struct SupabaseConfig: Sendable {
    let url: URL
    let anonKey: String

    static func load(bundle: Bundle = .main) -> SupabaseConfig? {
        guard let fileURL = bundle.url(forResource: "Supabase", withExtension: "plist"),
              let data = try? Data(contentsOf: fileURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let urlString = plist["SUPABASE_URL"] as? String,
              let anonKey = plist["SUPABASE_ANON_KEY"] as? String,
              let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https", url.host != nil,
              !anonKey.isEmpty, !anonKey.hasPrefix("YOUR_") else {
            return nil
        }
        return SupabaseConfig(url: url, anonKey: anonKey)
    }
}

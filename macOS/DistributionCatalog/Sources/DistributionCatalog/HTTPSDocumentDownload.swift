import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Downloads a small document over HTTPS, up to a maximum size.
public typealias DocumentDownload = @Sendable (URL, _ maximumBytes: Int) async throws -> Data

public enum HTTPSDocumentDownload {
  public static let download: DocumentDownload = { url, maximumBytes in
    var request = URLRequest(url: url)
    request.cachePolicy = .reloadIgnoringLocalCacheData
    request.timeoutInterval = 30
    request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    // One byte past the limit is enough to know that the document is too large.
    request.setValue("bytes=0-\(maximumBytes)", forHTTPHeaderField: "Range")
    let (data, response) = try await URLSession.shared.data(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard status == 200 || status == 206 else {
      throw DistributionCatalogError.unexpectedHTTPStatus(status)
    }
    guard response.url?.scheme == "https" else {
      throw DistributionCatalogError.unexpectedHTTPStatus(0)
    }
    guard data.count <= maximumBytes else { throw DistributionCatalogError.oversizedDocument }
    return data
  }
}

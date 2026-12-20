import Darwin
import Foundation

func webURL(from address: String) -> URL? {
    let input = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !input.isEmpty, input.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
        return nil
    }

    let lowercase = input.lowercased()
    let hasWebScheme = lowercase.hasPrefix("https://") || lowercase.hasPrefix("http://")
    let candidate = hasWebScheme ? input : "https://\(input)"
    guard let components = URLComponents(string: candidate),
          let url = components.url, let host = url.host, !host.isEmpty else {
        return nil
    }

    if components.rangeOfPort != nil {
        guard let port = components.port, (0...65535).contains(port) else { return nil }
    }

    if components.host?.hasPrefix("[") == true {
        var address = in6_addr()
        return hasWebScheme && inet_pton(AF_INET6, host, &address) == 1 ? url : nil
    }

    let domain = host.hasSuffix(".") ? host.dropLast() : host[...]
    let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
    if !hasWebScheme {
        guard labels.count > 1, components.user == nil, components.password == nil else {
            return nil
        }
    }

    let labelPattern = #"^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$"#
    guard !domain.isEmpty, domain.count <= 253,
          labels.allSatisfy({ $0.range(of: labelPattern, options: .regularExpression) != nil }) else {
        return nil
    }
    return url
}

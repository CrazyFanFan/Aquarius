import Foundation

extension String {
    func prettyPrintedJSON() -> String {
        if let stringData = data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: stringData, options: []),
           let data = try? JSONSerialization.data(
               withJSONObject: json,
               options: [.prettyPrinted, .withoutEscapingSlashes]
           ),
           let newString = String(data: data, encoding: .utf8) {
            return newString
        }

        return self
    }
}

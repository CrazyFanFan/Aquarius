import SwiftUI

struct ModuleNameView: View {
    let name: String
    let matchIndices: Set<String.Index>?

    var body: some View { highlightedName }

    private var highlightedName: Text {
        guard let matchIndices, !matchIndices.isEmpty else {
            return Text(name)
        }

        var result = Text("")
        var buffer = ""
        buffer.reserveCapacity(name.count)
        var isHighlighted: Bool?
        var hasAppendedText = false

        for index in name.indices {
            let current = matchIndices.contains(index)
            if let previous = isHighlighted, previous != current {
                if hasAppendedText {
                    result = result + (previous ? Text(buffer).bold().foregroundColor(.main) : Text(buffer))
                } else {
                    result = previous ? Text(buffer).bold().foregroundColor(.main) : Text(buffer)
                    hasAppendedText = true
                }
                buffer.removeAll(keepingCapacity: true)
            }
            buffer.append(name[index])
            isHighlighted = current
        }

        if let last = isHighlighted, !buffer.isEmpty {
            if hasAppendedText {
                result = result + (last ? Text(buffer).bold().foregroundColor(.main) : Text(buffer))
            } else {
                result = last ? Text(buffer).bold().foregroundColor(.main) : Text(buffer)
            }
        }
        return result
    }
}

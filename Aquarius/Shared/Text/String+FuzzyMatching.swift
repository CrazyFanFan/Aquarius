import Foundation

extension String {
    func fuzzyMatch(_ filter: String) -> Set<String.Index>? {
        if filter.isEmpty {
            return nil
        }

        func match(_ source: Substring, key: Substring) -> Set<String.Index>? {
            var indices: Set<Index> = []

            if let range = source.range(of: key) {
                var index = range.lowerBound
                while index < range.upperBound {
                    indices.insert(index)
                    index = source.index(after: index)
                }
                return indices
            }

            return nil
        }

        var indices: Set<Index> = []

        // perfect match first.
        if let matches = match(self[startIndex...], key: filter[filter.startIndex...]) {
            return matches
        }

        var filterIndex = filter.startIndex
        for index in self.indices {
            if self[index] == filter[filterIndex] {
                indices.insert(index)
                filterIndex = filter.index(after: filterIndex)

                if filterIndex == filter.endIndex {
                    return indices
                }

                let remainder = filter[filterIndex...]
                let sourceStart = self.index(after: index)
                if let matches = match(self[sourceStart...], key: remainder) {
                    return indices.union(matches)
                }
            }
        }
        return nil
    }
}

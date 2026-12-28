/// Which song follows the one that ended.
public enum PlayOrder {
    /// The songs below this one, in the order of the list. When the list changed and this song is no longer in it, the list from its top.
    public static func after<ID: Equatable>(_ id: ID, in list: [ID]) -> ArraySlice<ID> {
        guard let place = list.firstIndex(of: id) else { return list[...] }
        return list[(place + 1)...]
    }
}

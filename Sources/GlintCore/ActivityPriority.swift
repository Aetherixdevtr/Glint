extension Dashboard {
    /// An approval holds priority over other work. A terminal flash never hides ongoing work.
    public func foremost(preference: [Assistant]) -> (service: Assistant, state: Activity)? {
        for state in [Activity.waiting, .working, .failed, .done] {
            if let service = preference.first(where: { activity(for: $0) == state }) {
                return (service, state)
            }
        }
        return nil
    }
}

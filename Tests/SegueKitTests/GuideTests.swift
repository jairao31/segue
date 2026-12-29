import Testing
@testable import SegueKit

@Suite("The Guide") struct GuideTests {
    @Test func everyTopicAndItemHasItsOwnName() {
        #expect(Set(Guide.topics.map(\.id)).count == Guide.topics.count)
        for topic in Guide.topics { #expect(Set(topic.items.map(\.id)).count == topic.items.count, "\(topic.title)") }
    }

    @Test func everyTopicSaysSomething() {
        for topic in Guide.topics where topic.id != Guide.shortcuts { #expect(topic.items.count >= 3, "\(topic.title)") }
        for item in Guide.topics.flatMap(\.items) { #expect(item.text.hasSuffix(".") && item.text.count <= 170, "\(item.title)") }
    }

    @Test func eachStepOfTheStartLeadsSomewhere() {
        #expect(Guide.topics.first?.id == Guide.start)
        #expect(Guide.topic(Guide.start)?.items.allSatisfy { $0.place != nil } == true)
    }

    @Test func eachShortcutIsListedOnce() {
        let keys = Guide.shortcutGroups.flatMap(\.rows).map(\.keys)
        #expect(Set(keys).count == keys.count)
        #expect(keys.contains("⇧⌘F") && keys.contains("⌘6"))
    }

    @Test func searchFindsEveryWordAndPutsTitlesFirst() {
        #expect(Guide.search("  ").isEmpty)
        #expect(Guide.search("zebra").isEmpty)
        #expect(Guide.search("FULL player").first?.item.title == "Full Player")
        #expect(Guide.search("duplicates").first?.item.title == "Skip Duplicates")
        #expect(Guide.search("folder save").contains { $0.item.title == "Save to" })
    }
}

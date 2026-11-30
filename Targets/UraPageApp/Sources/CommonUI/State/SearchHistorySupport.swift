import Observation

/// 搜索页的历史支持：首次展示时创建 `SearchHistoryModel`、加载并记录提交过的关键词。
///
/// 三来源搜索页的「创建 → 加载 → 记录」时序完全一致；页面只持有本对象，
/// 不再各自复制一份 `@State` 模型与创建/记录方法。
@MainActor
@Observable
final class SearchHistorySupport {
    /// 本源搜索历史模型；首次 `prepare()` 后才存在。
    private(set) var model: SearchHistoryModel?

    @ObservationIgnored private let store: SearchHistoryStore
    @ObservationIgnored private let sourceID: ComicSourceID

    init(store: SearchHistoryStore, sourceID: ComicSourceID) {
        self.store = store
        self.sourceID = sourceID
    }

    /// 首次展示时创建模型并读取；重复调用只重复读取，不重建模型。
    func prepare() async {
        if model == nil {
            model = SearchHistoryModel(store: store, sourceID: sourceID)
        }

        await model?.load()
    }

    /// 记录刚提交的关键词（空串由 store 忽略）。
    func record(_ query: String) {
        Task { await model?.record(query) }
    }
}

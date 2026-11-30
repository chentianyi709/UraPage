import SwiftUI

/// 搜索未提交时的引导区：热门搜索词（可选标题）＋本源「最近搜索」。
///
/// 哔咔与禁漫的引导区版式相同，只是热门词标题不同；来源只提供数据与两个点击动作，
/// 滚动容器、间距与空历史处理都在这里统一。
struct SourceSearchIdleContent: View {
    /// 热门搜索区标题；`nil` 时不显示热门区。
    let hotSearchTitle: String?

    /// 热门搜索词模型；`nil` 时不显示热门区。
    let recommendations: SourceValueLoadModel<[String]>?

    /// 本源搜索历史；为空时整段不渲染。
    let history: SearchHistoryModel

    /// 点热门搜索词：填入并立即搜索（不写入「最近搜索」，与既有行为一致）。
    let onSelectRecommendation: (String) -> Void

    /// 点最近搜索词：填入、立即搜索并记录。
    let onSelectHistory: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let hotSearchTitle, let recommendations {
                    SourceHotSearchTermsView(
                        title: hotSearchTitle,
                        model: recommendations,
                        onSelect: onSelectRecommendation,
                    )
                }

                if !history.isEmpty {
                    SearchHistorySection(history: history, onSelect: onSelectHistory)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .scrollIndicators(.hidden)
    }
}

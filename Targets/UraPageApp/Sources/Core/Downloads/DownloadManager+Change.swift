import Foundation

// MARK: - 变更广播

extension DownloadManager {
    /// 新建一条下载变更流；调用方负责在生命周期结束时取消订阅。
    func makeChangeStream() -> AsyncStream<DownloadChange> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(
            of: DownloadChange.self,
            bufferingPolicy: .bufferingNewest(1),
        )
        changeContinuations[id] = continuation
        // 弱引用自身：continuation 由本 actor 持有，强引用会形成 actor → continuation → actor 的环。
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeContinuation(id) }
        }
        return stream
    }

    private func removeContinuation(_ id: UUID) {
        changeContinuations[id] = nil
    }

    /// 状态变化：递增版本并广播；消费方可以原地替换 summary，不必重读分页。
    func publishStructural(progress: DownloadedComicSummary? = nil) {
        structuralRevision &+= 1
        emit(progress: progress, isMembershipChange: false)
    }

    /// 列表成员变化（新增／删除作品）：消费方必须重读已加载窗口。
    func publishMembershipChange() {
        structuralRevision &+= 1
        emit(progress: nil, isMembershipChange: true)
    }

    /// 纯进度更新（逐页）：不递增版本，只刷新可直接套用的展示（列表百分比）。
    func publishProgress(_ summary: DownloadedComicSummary) {
        emit(progress: summary, isMembershipChange: false)
    }

    private func emit(progress: DownloadedComicSummary?, isMembershipChange: Bool) {
        let change = DownloadChange(
            revision: structuralRevision,
            progress: progress,
            isMembershipChange: isMembershipChange,
        )
        for continuation in changeContinuations.values {
            continuation.yield(change)
        }
    }
}

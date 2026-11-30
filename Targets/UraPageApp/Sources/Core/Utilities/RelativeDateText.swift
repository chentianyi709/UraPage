import Foundation

/// 相对日期文案的展示口径。
enum RelativeDateStyle {
    /// 评论：近期用「今天／昨天／N 天前」，超出 7 天后回退到具体日期（同年省年份、跨年写全）。
    case comment

    /// 列表：不显示具体日期，超过一年按周年向下取整显示「N 年前」。
    case list
}

/// 把日期折成相对文案；评论与列表封面共用同一套天数边界。
///
/// 三个来源的评论原始时间格式不同（禁漫 `MMM dd, yyyy`、哔咔 ISO 8601、绅士网页文本），
/// 解析留在各自 mapper，这里只统一「怎么说」。
///
/// 列表口径不出现具体日期：今天／昨天／N 天前（到 29 天）／N 个月前（30 天到不足一年）／
/// N 年前（周年向下取整）；未来时间按「今天」处理。
enum RelativeDateText {
    /// 生成相对文案。
    ///
    /// - Parameters:
    ///   - date: 要展示的时间。
    ///   - style: 评论或列表口径。
    ///   - now: 计算基准；默认当前时刻。
    ///   - calendar: 用户日历，决定「一天」的边界、跨年与周年计算。
    static func formatted(
        _ date: Date,
        style: RelativeDateStyle,
        now: Date = Date(),
        calendar: Calendar = .current,
    ) -> String {
        let startOfDate = calendar.startOfDay(for: date)
        let startOfToday = calendar.startOfDay(for: now)
        // 跨夏令时或日历异常时取不到天数差，按「今天」处理，避免退回空白文案。
        let dayDifference = calendar.dateComponents(
            [.day],
            from: startOfDate,
            to: startOfToday,
        )
        .day ?? 0

        switch style {
        case .comment:
            return commentText(
                for: date,
                dayDifference: dayDifference,
                now: now,
                calendar: calendar,
            )

        case .list:
            return listText(
                for: date,
                dayDifference: dayDifference,
                now: now,
                calendar: calendar,
            )
        }
    }

    // MARK: - 评论口径

    private static func commentText(
        for date: Date,
        dayDifference: Int,
        now: Date,
        calendar: Calendar,
    ) -> String {
        switch dayDifference {
        case 0:
            return "今天"
        case 1:
            return "昨天"
        case 2 ... 7:
            return "\(dayDifference)天前"
        default:
            return absoluteText(for: date, now: now, calendar: calendar)
        }
    }

    /// 超出「N 天前」的日期：同年省掉年份，跨年写全。
    private static func absoluteText(
        for date: Date,
        now: Date,
        calendar: Calendar,
    ) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = components.year,
              let month = components.month,
              let day = components.day
        else {
            return ""
        }

        return year == calendar.component(.year, from: now)
            ? "\(month)月\(day)日"
            : "\(year)年\(month)月\(day)日"
    }

    // MARK: - 列表口径

    private static func listText(
        for date: Date,
        dayDifference: Int,
        now: Date,
        calendar: Calendar,
    ) -> String {
        // 未来时间按「今天」处理：列表不展示具体日期，也不能出现负天数。
        if dayDifference <= 0 {
            return "今天"
        }

        switch dayDifference {
        case 1:
            return "昨天"
        case 2 ... 29:
            return "\(dayDifference)天前"
        default:
            break
        }

        // 周年向下取整：1 年 11 个月显示「1年前」，2 年多显示「2年前」。
        let years = calendar.dateComponents(
            [.year],
            from: calendar.startOfDay(for: date),
            to: calendar.startOfDay(for: now),
        )
        .year ?? 0
        if years >= 1 {
            return "\(years)年前"
        }

        // 不足一年：30 天起按月向下取整；364 天仍不到周年时归到 11 个月，避免出现「12个月前」。
        let months = min(11, max(1, dayDifference / 30))
        return "\(months)个月前"
    }
}

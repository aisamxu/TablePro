//
//  ResultChartConfiguration.swift
//  TablePro
//

import Foundation
import TableProPluginKit

/// The user's chart choices for a tab. Columns are named rather than indexed, so paging, sorting and
/// re-running keep the axes while an edited SELECT list cannot silently chart a different column that
/// happens to land on the same position. A choice that no longer resolves is kept, not erased, so it
/// comes back when the column does.
struct ResultChartConfiguration: Equatable, Hashable, Sendable {
    var chartType: ResultChartType
    var xColumn: ResultChartColumnID?
    var yColumn: ResultChartColumnID?
    var seriesColumn: ResultChartColumnID?
    var facetColumn: ResultChartColumnID?

    init(
        chartType: ResultChartType = .bar,
        xColumn: ResultChartColumnID? = nil,
        yColumn: ResultChartColumnID? = nil,
        seriesColumn: ResultChartColumnID? = nil,
        facetColumn: ResultChartColumnID? = nil
    ) {
        self.chartType = chartType
        self.xColumn = xColumn
        self.yColumn = yColumn
        self.seriesColumn = seriesColumn
        self.facetColumn = facetColumn
    }

    /// The first numeric column that is not part of the primary key. A leading auto-increment key
    /// plots as a straight diagonal, which tells the reader nothing about their data.
    /// Loaded rows steer the default away from a flag column whose values are all zero, which would
    /// draw a chart with no visible bars.
    static func defaultYColumn(in columns: [ResultChartColumn], rows: TableRows? = nil) -> ResultChartColumn? {
        let candidates = columns.filter(\.supportsY)
        guard !candidates.isEmpty else { return nil }
        let metadataChoice = candidates.first { !$0.isPrimaryKey } ?? candidates[0]
        guard let rows, rows.count > 0 else { return metadataChoice }

        let sampleCount = min(rows.count, 128)
        var best: (column: ResultChartColumn, score: Int)?
        for column in candidates {
            var firstValue: Double?
            var hasNonZero = false
            var varies = false
            var valuesSeen = 0
            for index in 0..<sampleCount {
                guard let row = rows.materializedRow(at: index),
                      row.values.indices.contains(column.index) else { continue }
                guard case .text(let raw) = row.values[column.index] else { continue }
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let normalized = JsonNumberNormalizer.numberLiteral(from: trimmed),
                      let value = Double(normalized),
                      value.isFinite else { continue }
                valuesSeen += 1
                if value != 0 { hasNonZero = true }
                if let firstValue {
                    if value != firstValue { varies = true }
                } else {
                    firstValue = value
                }
            }
            guard valuesSeen > 0 else { continue }
            let score = (hasNonZero ? 4 : 0) + (varies ? 2 : 0) + (column.isPrimaryKey ? 0 : 1)
            if score > (best?.score ?? -1) {
                best = (column, score)
            }
        }
        return best?.column ?? metadataChoice
    }

    func resolved(in columns: [ResultChartColumn], rows: TableRows? = nil) -> Resolved? {
        let resolvedY = columns.first { $0.id == yColumn && $0.supportsY }
            ?? Self.defaultYColumn(in: columns, rows: rows)
        guard let resolvedY else { return nil }

        return Resolved(
            chartType: chartType,
            xColumn: columns.first { $0.id == xColumn && $0.xAxisKind != nil },
            yColumn: resolvedY,
            seriesColumn: columns.first { $0.id == seriesColumn && $0.supportsSeries },
            facetColumn: columns.first { $0.id == facetColumn && $0.supportsSeries }
        )
    }

    struct Resolved: Equatable, Sendable {
        let chartType: ResultChartType
        let xColumn: ResultChartColumn?
        let yColumn: ResultChartColumn
        let seriesColumn: ResultChartColumn?
        let facetColumn: ResultChartColumn?

        /// No X column means the row number, which is a numeric axis.
        var xAxisKind: ResultChartColumn.AxisKind {
            xColumn?.xAxisKind ?? .number
        }

        /// Every column the projection reads, and nothing else. The projection key holds this
        /// rather than its own list, so a new axis cannot be left out of the key and leave a stale
        /// projection on screen.
        var columnIDs: ColumnIDs {
            ColumnIDs(x: xColumn?.id, y: yColumn.id, series: seriesColumn?.id, facet: facetColumn?.id)
        }
    }

    struct ColumnIDs: Hashable, Sendable {
        let x: ResultChartColumnID?
        let y: ResultChartColumnID
        let series: ResultChartColumnID?
        let facet: ResultChartColumnID?
    }
}

import { useState, type CSSProperties, type ReactNode } from 'react'
import { niceScale } from '../chartData'
import { formatPaiseCompact } from '../money'
import { useWidth } from '../hooks/useWidth'

export type LineSeries = {
  name: string
  color: string
  // One value per point; null leaves a gap.
  values: (number | null)[]
  dashed?: boolean
  // Dots on a dashed line too (a dashed line has none unless asked).
  dots?: boolean
}

export type LinePoint = {
  key: string
  // Under the point, e.g. "Nov". `strong` draws it bold (the month under way).
  label: string
  strong?: boolean
  // Drawn hollow: a value that is not final yet (this month so far).
  open?: boolean
  ariaLabel: string
  tooltip: { title: string; lines: string[] }
}

type Props = {
  title: string
  subtitle?: ReactNode
  points: LinePoint[]
  series: LineSeries[]
  children?: ReactNode
}

const LEFT = 48
const RIGHT = 14
const TOP = 14
const PLOT_H = 190
const AXIS_H = 24
const HEIGHT = TOP + PLOT_H + AXIS_H

/**
 * Lines over time in hand-drawn SVG, sized to the card. One transparent button per point gives
 * hover and keyboard focus a tooltip and an accessible name; the SVG itself is hidden from screen
 * readers.
 */
export default function LineChart({ title, subtitle, points, series, children }: Props) {
  const [ref, width] = useWidth<HTMLDivElement>()
  const [active, setActive] = useState<number | null>(null)

  const high = Math.max(1, ...series.flatMap((s) => s.values.map((v) => v ?? 0)))
  const { step } = niceScale(high)
  const yMax = Math.max(step, Math.ceil(high / step) * step)
  const y = (v: number) => TOP + ((yMax - v) / yMax) * PLOT_H
  const ticks: number[] = []
  for (let t = 0; t <= yMax + step / 2; t += step) ticks.push(t)

  const plotW = Math.max(0, width - LEFT - RIGHT)
  const slot = points.length > 0 ? plotW / points.length : 0
  const cx = (i: number) => LEFT + slot * i + slot / 2
  const point = active !== null ? points[active] : null
  // Every label when they fit, otherwise every other one; the month under way always, and then not
  // its neighbours, so two labels never touch.
  const every = slot < 34 ? 2 : 1
  const strong = points.findIndex((p) => p.strong)
  const labelled = (i: number) =>
    i === strong || (i % every === 0 && (every === 1 || strong < 0 || Math.abs(i - strong) > 1))

  const path = (values: (number | null)[]) => {
    let d = ''
    let pen = false
    values.forEach((v, i) => {
      if (v === null) {
        pen = false
        return
      }
      d += `${pen ? 'L' : 'M'}${cx(i)},${y(v)} `
      pen = true
    })
    return d.trim()
  }

  return (
    <article className="card chart line-chart">
      <div className="chart-head">
        <h2>{title}</h2>
        {subtitle && <span className="muted">{subtitle}</span>}
      </div>
      {children}
      <ul className="legend" aria-label="Legend">
        {series.map((s) => (
          <li key={s.name}>
            <span
              className={s.dashed ? 'legend-line dashed' : 'legend-line'}
              style={{ '--c': s.color } as CSSProperties}
              aria-hidden="true"
            />
            {s.name}
          </li>
        ))}
      </ul>
      <div className="svg-chart" ref={ref}>
        {width > 0 && (
          <svg width={width} height={HEIGHT} aria-hidden="true" focusable="false">
            {ticks.map((t) => (
              <g key={t}>
                <line className={t === 0 ? 'grid zero' : 'grid'} x1={LEFT} x2={LEFT + plotW} y1={y(t)} y2={y(t)} />
                <text className="axis" x={LEFT - 6} y={y(t)} textAnchor="end" dominantBaseline="middle">
                  {formatPaiseCompact(t)}
                </text>
              </g>
            ))}
            {active !== null && (
              <line className="guide" x1={cx(active)} x2={cx(active)} y1={TOP} y2={TOP + PLOT_H} />
            )}
            {series.map((s) => (
              <g key={s.name} style={{ '--c': s.color } as CSSProperties}>
                <path className={s.dashed ? 'line dashed' : 'line'} d={path(s.values)} />
                {(!s.dashed || s.dots) &&
                  s.values.map((v, i) =>
                    v === null ? null : (
                      <circle
                        key={points[i].key}
                        className={points[i].open ? 'dot open' : 'dot'}
                        cx={cx(i)}
                        cy={y(v)}
                        r={active === i ? 6 : 4}
                      />
                    ),
                  )}
              </g>
            ))}
            {points.map((p, i) =>
              labelled(i) ? (
                <text
                  key={p.key}
                  className={p.strong ? 'axis strong' : 'axis'}
                  x={cx(i)}
                  y={HEIGHT - 6}
                  textAnchor="middle"
                >
                  {p.label}
                </text>
              ) : null,
            )}
          </svg>
        )}
        <ol className="column-targets" style={{ left: LEFT, width: plotW, top: TOP, height: PLOT_H }}>
          {points.map((p, i) => (
            <li key={p.key}>
              <button
                type="button"
                className="column-target"
                aria-label={p.ariaLabel}
                onPointerEnter={() => setActive(i)}
                onPointerLeave={() => setActive((k) => (k === i ? null : k))}
                onFocus={() => setActive(i)}
                onBlur={() => setActive((k) => (k === i ? null : k))}
              />
            </li>
          ))}
        </ol>
        {point && active !== null && (
          <div
            className="chart-tooltip svg-tooltip"
            role="presentation"
            style={{ left: Math.max(0, Math.min(width - 200, cx(active) - 100)) }}
          >
            <strong>{point.tooltip.title}</strong>
            {point.tooltip.lines.map((line) => (
              <div key={line}>{line}</div>
            ))}
          </div>
        )}
      </div>
    </article>
  )
}

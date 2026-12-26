// A small in-memory stand-in for the Spring Boot API, used only by the Playwright tests.
// It follows the real API's shapes and the rules the UI depends on (protected Other,
// no delete with expenses, pagination, pending pay day), not every backend rule.
// Dates are relative to today in India so the tests keep working as time passes.
//
// POST /__reset with {"onboarded": true|false} restores a known state before each test.

import http from 'node:http'

const PORT = Number(process.env.MOCK_API_PORT ?? 8080)

const IST = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'Asia/Kolkata',
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
})
const today = () => IST.format(new Date())
function addDays(iso, days) {
  const [y, m, d] = iso.split('-').map(Number)
  const date = new Date(Date.UTC(y, m - 1, d + days))
  return date.toISOString().slice(0, 10)
}

// Monthly due dates, as in MonthlySchedule.java: days past the end of a month fall on its last day.
function occurrenceIn(year, month, day) {
  const last = new Date(Date.UTC(year, month, 0)).getUTCDate()
  return `${year}-${String(month).padStart(2, '0')}-${String(Math.min(day, last)).padStart(2, '0')}`
}
function firstOnOrAfter(iso, day) {
  const [y, m] = iso.split('-').map(Number)
  const here = occurrenceIn(y, m, day)
  return here >= iso ? here : m === 12 ? occurrenceIn(y + 1, 1, day) : occurrenceIn(y, m + 1, day)
}
function following(iso, day) {
  const [y, m] = iso.split('-').map(Number)
  return m === 12 ? occurrenceIn(y + 1, 1, day) : occurrenceIn(y, m + 1, day)
}

// Weekly (dayOfWeek 1 = Monday), monthly and yearly rules, like the server's Schedule.
function isoWeekday(iso) {
  const day = new Date(`${iso}T00:00:00Z`).getUTCDay()
  return day === 0 ? 7 : day
}
function plusDays(iso, days) {
  const d = new Date(`${iso}T00:00:00Z`)
  d.setUTCDate(d.getUTCDate() + days)
  return d.toISOString().slice(0, 10)
}
function scheduleOf(body) {
  const frequency = body.frequency ?? 'MONTHLY'
  return {
    frequency,
    dayOfMonth: frequency === 'WEEKLY' ? null : body.dayOfMonth,
    dayOfWeek: frequency === 'WEEKLY' ? body.dayOfWeek : null,
    monthOfYear: frequency === 'YEARLY' ? body.monthOfYear : null,
  }
}
function ruleFirstOnOrAfter(r, iso) {
  const [y] = iso.split('-').map(Number)
  if (r.frequency === 'WEEKLY') return plusDays(iso, (r.dayOfWeek - isoWeekday(iso) + 7) % 7)
  if (r.frequency === 'YEARLY') {
    const here = occurrenceIn(y, r.monthOfYear, r.dayOfMonth)
    return here >= iso ? here : occurrenceIn(y + 1, r.monthOfYear, r.dayOfMonth)
  }
  return firstOnOrAfter(iso, r.dayOfMonth)
}
function ruleFollowing(r, iso) {
  const [y] = iso.split('-').map(Number)
  if (r.frequency === 'WEEKLY') return plusDays(iso, 7)
  if (r.frequency === 'YEARLY') return occurrenceIn(y + 1, r.monthOfYear, r.dayOfMonth)
  return following(iso, r.dayOfMonth)
}
function ruleInSamePeriod(r, iso) {
  const [y, m] = iso.split('-').map(Number)
  if (r.frequency === 'WEEKLY') return plusDays(iso, r.dayOfWeek - isoWeekday(iso))
  if (r.frequency === 'YEARLY') return occurrenceIn(y, r.monthOfYear, r.dayOfMonth)
  return occurrenceIn(y, m, r.dayOfMonth)
}

const PRESETS = {
  BALANCED: [50, 30, 20],
  HIGH_RENT: [60, 20, 20],
  SAVER: [50, 20, 30],
  LOW_COST: [40, 30, 30],
}

// Like the server: the allocations are split from salary + bonus; 50/30/20 by default.
function split(salaryPaise, bonusPaise = 0, [needsPct, wantsPct, savingsPct] = PRESETS.BALANCED) {
  const income = salaryPaise + bonusPaise
  const needsPaise = Math.floor((income * needsPct) / 100)
  const wantsPaise = Math.floor((income * wantsPct) / 100)
  return {
    bonusPaise,
    needsPct,
    wantsPct,
    savingsPct,
    needsPaise,
    wantsPaise,
    savingsPaise: income - needsPaise - wantsPaise,
  }
}

const pctOf = (cycle) => [cycle.needsPct, cycle.wantsPct, cycle.savingsPct]

let state

function reset({ onboarded = true, salaryConfirmed = true, year = false } = {}) {
  let next = 0
  const id = (prefix) => `${prefix}${++next}`
  const start = addDays(today(), -10)
  const categories = [
    ['Rent', 'NEED'],
    ['Groceries', 'NEED'],
    ['Dining', 'WANT'],
    ['Shopping', 'WANT'],
    ['Investments', 'INVESTMENT'],
    ['Other', null],
  ].map(([name, type]) => ({ id: id('c'), name, type, archived: false }))
  const categoryId = (name) => categories.find((c) => c.name === name).id

  const expenses = []
  if (onboarded) {
    // 23 small expenses spread over the last 10 days, plus one in Other.
    for (let i = 0; i < 23; i++) {
      expenses.push({
        id: id('e'),
        categoryId: categoryId(i % 2 ? 'Dining' : 'Groceries'),
        type: i % 2 ? 'WANT' : 'NEED',
        amountPaise: 10_000 + i * 100,
        expenseDate: addDays(today(), -(9 - (i % 10))),
        description: `Expense ${i + 1}`,
        createdOrder: i,
        createdAt: `${addDays(today(), -(9 - (i % 10)))}T06:30:00Z`,
      })
    }
    expenses.push({
      id: id('e'),
      categoryId: categoryId('Other'),
      type: 'WANT',
      amountPaise: 55_500,
      expenseDate: today(),
      description: 'Gift for Asha',
      createdOrder: 99,
      createdAt: `${today()}T04:54:00Z`,
    })
  }

  state = {
    id,
    // Order of events, so an expense can be "after" an account balance was typed.
    seq: () => ++next,
    resetTokenUsed: false,
    me: {
      id: 'u1',
      email: 'test@example.com',
      name: null,
      showName: true,
      openingBalancePaise: null,
      payDay: onboarded ? 25 : null,
      pendingPayDay: null,
      pendingPayDayFrom: null,
      demo: false,
    },
    cycles: onboarded
      ? [
          {
            periodStart: addDays(start, -31),
            periodEnd: addDays(start, -1),
            salaryPaise: 5_000_000,
            ...split(5_000_000),
            salaryConfirmed: true,
          },
          {
            periodStart: start,
            periodEnd: addDays(start, 30),
            salaryPaise: 5_000_000,
            ...split(5_000_000),
            salaryConfirmed,
          },
        ]
      : [],
    categories,
    expenses,
    recurring: [],
    dismissedSuggestions: [],
    goals: [],
    friends: [],
    accounts: [],
    shares: [],
    friendPayments: [],
    notificationSettings: {
      recurringDue: true,
      eveningReminder: true,
      budgetAlerts: true,
      cycleSummary: true,
      goalMilestones: true,
    },
    pushSubscriptions: [],
  }
  if (year && onboarded) addYear(id, categoryId)
}

// {"year": true}: like the demo account, 11 finished cycles of history before this one, each with a
// realistic month of spending (more shopping in the Diwali month, a trip in the last one).
function addYear(id, categoryId) {
  const earliest = state.cycles[0]
  for (let k = 0; k < 10; k++) {
    const end = addDays(state.cycles[0].periodStart, -1)
    state.cycles.unshift({ ...earliest, periodStart: addDays(end, -30), periodEnd: end, salaryConfirmed: true })
  }
  let seed = 7
  const random = () => ((seed = (seed * 16807) % 2147483647) / 2147483647)
  const add = (date, rupees, description, name, type) =>
    state.expenses.push({
      id: id('e'),
      categoryId: categoryId(name),
      type,
      amountPaise: rupees * 100,
      expenseDate: date,
      description,
      createdOrder: state.expenses.length + 100,
      createdAt: `${date}T06:30:00Z`,
    })
  state.cycles.slice(0, -1).forEach((c, k) => {
    const day = (n) => addDays(c.periodStart, n)
    add(day(0), 22_000, 'House rent', 'Rent', 'NEED')
    add(day(1), 5_000, 'Index fund SIP', 'Investments', 'INVESTMENT')
    for (let w = 0; w < 4; w++) add(day(2 + w * 7), Math.round(1_800 + random() * 1_400), 'BigBasket order', 'Groceries', 'NEED')
    const dining = 4 + Math.floor(random() * 6) + (k === 9 || k === 10 ? 4 : 0)
    for (let d = 0; d < dining; d++) add(day(3 + d * 3), Math.round(300 + random() * 700), 'Swiggy dinner', 'Dining', 'WANT')
    add(day(15), Math.round(800 + random() * 2_000) + (k === 8 ? 10_000 : 0), k === 8 ? 'Diwali shopping' : 'Clothes', 'Shopping', 'WANT')
  })
}
reset()

const currentCycle = () => state.cycles.at(-1)

function report(cycle) {
  const inCycle = state.expenses.filter((e) => e.expenseDate >= cycle.periodStart && e.expenseDate <= cycle.periodEnd)
  const sum = (type) => inCycle.filter((e) => e.type === type).reduce((total, e) => total + e.amountPaise, 0)
  const needs = sum('NEED')
  const wants = sum('WANT')
  const invested = sum('INVESTMENT')
  const byCategory = new Map()
  for (const e of inCycle) {
    const key = `${e.categoryId}:${e.type}`
    const category = state.categories.find((c) => c.id === e.categoryId)
    const row = byCategory.get(key) ?? {
      categoryId: e.categoryId,
      name: category.name,
      archived: category.archived,
      type: e.type,
      spentPaise: 0,
      expenseCount: 0,
    }
    row.spentPaise += e.amountPaise
    row.expenseCount += 1
    byCategory.set(key, row)
  }
  const saved = cycle.salaryPaise + cycle.bonusPaise - needs - wants
  const total = Math.round((Date.parse(cycle.periodEnd) - Date.parse(cycle.periodStart)) / 86_400_000) + 1
  const elapsed = Math.min(total, Math.round((Date.parse(today()) - Date.parse(cycle.periodStart)) / 86_400_000) + 1)
  const line = (allocated, spent) => ({
    allocatedPaise: allocated,
    spentPaise: spent,
    remainingPaise: allocated - spent,
    overspent: spent > allocated,
  })
  return {
    cycle,
    days: { total, elapsed, remaining: total - elapsed },
    needs: line(cycle.needsPaise, needs),
    wants: line(cycle.wantsPaise, wants),
    savings: { plannedPaise: cycle.savingsPaise, savedPaise: saved, investedPaise: invested, deficit: saved < 0 },
    totalLoggedPaise: needs + wants + invested,
    spendingExceedsSalary: needs + wants + invested > cycle.salaryPaise + cycle.bonusPaise,
    expenseCount: inCycle.length,
    categories: [...byCategory.values()].sort((a, b) => b.spentPaise - a.spentPaise),
    lastExpenseLoggedOn: state.expenses.length ? today() : null,
    daysSinceLastExpenseLogged: state.expenses.length ? 0 : null,
    daily: dailyRows(inCycle),
  }
}

// Sparse, like the API: one row per day and type with something logged, oldest first.
function dailyRows(expenses) {
  const rows = new Map()
  for (const e of expenses) {
    const key = `${e.expenseDate}|${e.type}`
    const row = rows.get(key) ?? { date: e.expenseDate, type: e.type, spentPaise: 0 }
    row.spentPaise += e.amountPaise
    rows.set(key, row)
  }
  return [...rows.values()].sort((a, b) => a.date.localeCompare(b.date) || a.type.localeCompare(b.type))
}

function historyItem(cycle) {
  const r = report(cycle)
  return {
    cycle,
    needsSpentPaise: r.needs.spentPaise,
    wantsSpentPaise: r.wants.spentPaise,
    investedPaise: r.savings.investedPaise,
    savedPaise: r.savings.savedPaise,
    expenseCount: r.expenseCount,
  }
}

const recurringView = (r) => ({ ...r, due: !r.paused && r.nextDueDate <= today() })

function addExpense(res, body) {
  // Like the API: the same clientId returns the expense already stored.
  const existing = body.clientId && state.expenses.find((e) => e.clientId === body.clientId)
  if (existing) return existing
  const category = state.categories.find((c) => c.id === body.categoryId)
  if (!category) return fail(res, 404, 'Category not found')
  if (category.archived) return fail(res, 409, 'This category is archived')
  if (category.type === null && !body.type) return fail(res, 400, 'Type is required for this category')
  const expense = {
    id: state.id('e'),
    categoryId: category.id,
    type: category.type ?? body.type,
    amountPaise: body.amountPaise,
    expenseDate: body.expenseDate ?? today(),
    description: body.description,
    paymentMethod: body.paymentMethod ?? null,
    accountId: body.accountId ?? null,
    seq: state.seq(),
    createdOrder: 1000 + state.expenses.length,
    clientId: body.clientId,
    createdAt: new Date().toISOString(),
  }
  state.expenses.push(expense)
  return expense
}

// The list's filters, like ExpenseFilter on the server: dates, category, type and a description search.
function filtered(params) {
  const from = params.get('from') ?? '1900-01-01'
  const to = params.get('to') ?? '9999-12-31'
  const categoryId = params.get('categoryId')
  const type = params.get('type')
  const q = params.get('q')?.trim().toLowerCase()
  return state.expenses.filter(
    (e) =>
      e.expenseDate >= from &&
      e.expenseDate <= to &&
      (!categoryId || e.categoryId === categoryId) &&
      (!type || e.type === type) &&
      (!q || e.description.toLowerCase().includes(q)),
  )
}

const publicExpense = ({ createdOrder: _order, clientId: _client, ...expense }) => ({
  ...expense,
  sharedPaise: state.shares.filter((s) => s.expenseId === expense.id).reduce((t, s) => t + s.amountPaise, 0),
})

function send(res, status, body) {
  res.writeHead(status, body === undefined ? {} : { 'content-type': 'application/json' })
  res.end(body === undefined ? '' : JSON.stringify(body))
}

function fail(res, status, message) {
  const error = { 400: 'Bad Request', 404: 'Not Found', 409: 'Conflict' }[status]
  send(res, status, { error, message })
}

function handle(req, res, body) {
  const url = new URL(req.url, 'http://localhost')
  const path = url.pathname
  const method = req.method

  if (path === '/__reset') {
    reset(body)
    return send(res, 204)
  }
  if (path === '/api/ping') {
    res.end('ok')
    return
  }
  if (path === '/api/auth/refresh' && state.signedOut) return fail(res, 401, 'Invalid refresh token')
  if (path === '/api/auth/login') {
    // Logging in during the grace period keeps the account.
    const accountRestored = state.deletionScheduled === true
    Object.assign(state, { deletionScheduled: false, signedOut: false })
    return send(res, 200, { accessToken: 'test-token', accountRestored })
  }
  // "Try the demo": the same data, signed in as a read-only demo account.
  if (path === '/api/auth/demo') {
    Object.assign(state.me, { demo: true, name: 'Asha', email: 'asha.demo@example.com' })
    return send(res, 200, { accessToken: 'test-token', accountRestored: false })
  }
  if (state.me.demo && method !== 'GET' && !path.startsWith('/api/auth/')) {
    return send(res, 403, {
      error: 'Forbidden',
      message: 'The demo is read-only. Create your own account to add and change expenses.',
    })
  }
  if (path === '/api/auth/register') {
    if (!body.name?.trim()) return fail(res, 400, 'Name is required')
    // Registering signs in as the test user, who starts over without setup.
    reset({ onboarded: false })
    state.me.name = body.name.trim().replace(/\s+/g, ' ')
    return send(res, 201, { accessToken: 'test-token', accountRestored: false })
  }
  if (path === '/api/auth/refresh') {
    return send(res, 200, { accessToken: 'test-token', accountRestored: false })
  }
  if (path === '/api/auth/logout') return send(res, 204)
  if (path === '/api/account/deletion') {
    if (!body.password) return fail(res, 400, 'Password is required')
    if (body.password !== 'password123') return fail(res, 400, 'Password is incorrect')
    // Every session ends: the refresh cookie stops working until the next login.
    Object.assign(state, { deletionScheduled: true, signedOut: true })
    return send(res, 202, { deleteAfter: `${addDays(today(), 7)}T10:00:00+05:30` })
  }
  if (path === '/api/account/reset') {
    if (!body.password) return fail(res, 400, 'Password is required')
    if (body.password !== 'password123') return fail(res, 400, 'Password is incorrect')
    // Everything goes except the account, the name and the notification settings; still signed in.
    const { me, notificationSettings, pushSubscriptions } = state
    reset({ onboarded: false })
    Object.assign(state.me, { name: me.name, showName: me.showName })
    Object.assign(state, { notificationSettings, pushSubscriptions })
    return send(res, 204)
  }
  // Reset flow: any email gets 202; only the token below is "valid", and only once.
  if (path === '/api/auth/forgot-password') return send(res, 202)
  if (path === '/api/auth/reset-password') {
    if (body.token !== 'valid-reset-token' || state.resetTokenUsed) {
      return fail(res, 400, 'This reset link is invalid or has expired. Request a new one.')
    }
    if (!body.password || body.password.length < 8) return fail(res, 400, 'Password must be at least 8 characters')
    state.resetTokenUsed = true
    return send(res, 204)
  }
  if (path === '/api/me') return send(res, 200, state.me)

  if (path === '/api/onboarding') {
    if (state.me.payDay !== null) return fail(res, 409, 'Setup already completed')
    state.me.payDay = body.payDay
    state.me.openingBalancePaise = body.openingBalancePaise ?? null
    const start = addDays(today(), -10)
    state.cycles.push({
      periodStart: start,
      periodEnd: addDays(start, 30),
      salaryPaise: body.salaryPaise,
      ...split(body.salaryPaise, 0, PRESETS[body.split ?? 'BALANCED']),
      salaryConfirmed: true,
    })
    return send(res, 201, { payDay: body.payDay, cycle: currentCycle() })
  }
  if (state.me.payDay === null && path.startsWith('/api/cycles')) return fail(res, 409, 'Complete setup first')

  if (path === '/api/cycles/current') return send(res, 200, currentCycle())
  if (path === '/api/cycles/current/report') return send(res, 200, report(currentCycle()))
  if (path === '/api/cycles/report') {
    const date = url.searchParams.get('date')
    const cycle = state.cycles.find((c) => c.periodStart <= date && date <= c.periodEnd)
    return cycle ? send(res, 200, report(cycle)) : fail(res, 404, 'No cycle contains that date')
  }
  if (path === '/api/cycles/history') {
    const date = url.searchParams.get('date') ?? today()
    const count = Number(url.searchParams.get('count') ?? 6)
    if (!(count >= 1 && count <= 12)) return fail(res, 400, 'Count must be between 1 and 12')
    const index = state.cycles.findIndex((c) => c.periodStart <= date && date <= c.periodEnd)
    if (index < 0) return fail(res, 404, 'No cycle contains that date')
    return send(res, 200, state.cycles.slice(Math.max(0, index - count + 1), index + 1).map(historyItem))
  }
  if (path === '/api/reports/cycles') return send(res, 200, state.cycles.map(historyItem))
  if (path === '/api/reports/last-cycle-summary') {
    // Like the server without AI, shortened: the saving line and the biggest category.
    const last = state.cycles.at(-2)
    const inCycle = last ? state.expenses.filter((e) => e.expenseDate >= last.periodStart && e.expenseDate <= last.periodEnd) : []
    if (!last || inCycle.length === 0) return send(res, 200, { cycle: null, lines: [], usedAi: false })
    const rupees = (paise) => `₹${Math.round(paise / 100).toLocaleString('en-IN')}`
    const spent = inCycle.filter((e) => e.type !== 'INVESTMENT').reduce((t, e) => t + e.amountPaise, 0)
    const saved = last.salaryPaise - spent
    return send(res, 200, {
      cycle: last,
      lines: [
        `Saved ${rupees(saved)} of the ${rupees(last.salaryPaise)} income (${Math.round((saved * 100) / last.salaryPaise)}%).`,
        'Needs and wants both stayed within plan.',
      ],
      usedAi: false,
    })
  }
  if (path === '/api/reports/categories') {
    const count = Number(url.searchParams.get('count') ?? 6)
    if (!(count >= 1 && count <= 12)) return fail(res, 400, 'Count must be between 1 and 12')
    const cycles = state.cycles.slice(-count)
    const rows = cycles.flatMap((c) => report(c).categories.map((row) => ({ periodStart: c.periodStart, ...row })))
    return send(res, 200, { cycles, rows })
  }
  // Notifications. The browser tests run against the dev server, which has no service worker,
  // so only the settings round trip matters here.
  if (path === '/api/notifications/key') return send(res, 200, { publicKey: null })
  if (path === '/api/notifications/settings' && method === 'GET') return send(res, 200, state.notificationSettings)
  if (path === '/api/notifications/settings' && method === 'PUT') {
    const keys = ['recurringDue', 'eveningReminder', 'budgetAlerts', 'cycleSummary']
    if (!keys.every((k) => typeof body[k] === 'boolean')) return fail(res, 400, 'All four settings are required')
    state.notificationSettings = {
      ...Object.fromEntries(keys.map((k) => [k, body[k]])),
      // Left out by an older client: stays as it was.
      goalMilestones: typeof body.goalMilestones === 'boolean' ? body.goalMilestones : state.notificationSettings.goalMilestones,
    }
    return send(res, 200, state.notificationSettings)
  }
  if (path === '/api/notifications/subscribe') {
    state.pushSubscriptions = [...state.pushSubscriptions.filter((s) => s.endpoint !== body.endpoint), body]
    return send(res, 204)
  }
  if (path === '/api/notifications/unsubscribe') {
    state.pushSubscriptions = state.pushSubscriptions.filter((s) => s.endpoint !== body.endpoint)
    return send(res, 204)
  }
  if (path === '/api/notifications/test') {
    if (state.pushSubscriptions.length === 0) return fail(res, 409, 'Turn on notifications on a device first')
    const n = state.pushSubscriptions.length
    return send(res, 202, { devices: n, delivered: n })
  }
  if (path === '/api/reports/year') {
    const year = Number(url.searchParams.get('year'))
    if (!(year >= 2000 && year <= 9999)) return fail(res, 400, 'Year must be between 2000 and 9999')
    const cycles = state.cycles.filter((c) => c.periodStart.startsWith(`${year}-`))
    const rows = cycles.flatMap((c) => report(c).categories.map((row) => ({ periodStart: c.periodStart, ...row })))
    return send(res, 200, { cycles, rows })
  }
  if (path === '/api/reports/insights' && method === 'POST') {
    const facts = (body.facts ?? []).filter((f) => typeof f === 'string' && f.trim())
    if (facts.length === 0 || facts.length > 10) return fail(res, 400, 'Send between 1 and 10 facts')
    if (facts.some((f) => f.length > 300)) return fail(res, 400, 'Each fact must be at most 300 characters')
    // Stands in for the AI: the first facts back as they are, marked as worded by AI.
    return send(res, 200, { lines: facts.slice(0, 3), usedAi: true })
  }
  if (path === '/api/reports/weekly') {
    const weeks = Number(url.searchParams.get('weeks') ?? 8)
    if (!(weeks >= 1 && weeks <= 26)) return fail(res, 400, 'Weeks must be between 1 and 26')
    const [y, m, d] = today().split('-').map(Number)
    const weekday = (new Date(Date.UTC(y, m - 1, d)).getUTCDay() + 6) % 7
    const from = addDays(today(), -weekday - 7 * (weeks - 1))
    const inRange = state.expenses.filter((e) => e.expenseDate >= from && e.expenseDate <= today())
    return send(res, 200, {
      from,
      to: today(),
      cycles: state.cycles.filter((c) => c.periodEnd >= from && c.periodStart <= today()),
      daily: dailyRows(inRange),
    })
  }
  if (path === '/api/cycles/current/salary/confirm') {
    currentCycle().salaryConfirmed = true
    return send(res, 200, currentCycle())
  }
  if (path === '/api/cycles/current/split') {
    if (!PRESETS[body.split]) return fail(res, 400, 'Malformed request body')
    const c = currentCycle()
    Object.assign(c, split(c.salaryPaise, c.bonusPaise, PRESETS[body.split]))
    return send(res, 200, c)
  }
  if (path === '/api/cycles/current/bonus') {
    if (!(body.bonusPaise >= 0)) return fail(res, 400, 'Bonus must be between ₹0 and ₹1,00,00,000')
    const c = currentCycle()
    Object.assign(c, split(c.salaryPaise, body.bonusPaise, pctOf(c)))
    return send(res, 200, c)
  }
  if (path === '/api/cycles/current/salary') {
    const c = currentCycle()
    Object.assign(c, {
      salaryPaise: body.salaryPaise,
      ...split(body.salaryPaise, c.bonusPaise, pctOf(c)),
      salaryConfirmed: true,
    })
    return send(res, 200, currentCycle())
  }
  if (path === '/api/settings/opening-balance') {
    state.me.openingBalancePaise = body.openingBalancePaise ?? null
    return send(res, 200, { openingBalancePaise: state.me.openingBalancePaise })
  }
  if (path === '/api/settings/name') {
    const name = body.name?.trim().replace(/\s+/g, ' ') || null
    if (name && name.length > 50) return fail(res, 400, 'Name must be at most 50 characters')
    state.me.name = name
    if (typeof body.showName === 'boolean') state.me.showName = body.showName
    return send(res, 200, { name, showName: state.me.showName })
  }
  if (path === '/api/settings/pay-day') {
    if (body.payDay === state.me.payDay) {
      Object.assign(state.me, { pendingPayDay: null, pendingPayDayFrom: null })
    } else {
      Object.assign(state.me, { pendingPayDay: body.payDay, pendingPayDayFrom: addDays(currentCycle().periodEnd, 32) })
    }
    const { payDay, pendingPayDay, pendingPayDayFrom } = state.me
    return send(res, 200, { payDay, pendingPayDay, pendingPayDayFrom })
  }

  if (path === '/api/categories' && method === 'GET') {
    const all = url.searchParams.get('includeArchived') === 'true'
    return send(
      res,
      200,
      state.categories.filter((c) => all || !c.archived),
    )
  }
  if (path === '/api/categories' && method === 'POST') {
    if (state.categories.some((c) => c.name.toLowerCase() === body.name.toLowerCase())) {
      return fail(res, 409, 'A category with this name already exists')
    }
    const category = {
      id: state.id('c'),
      name: body.name,
      type: body.type,
      archived: false,
      emoji: body.emoji || null,
      limitPaise: body.limitPaise || null,
    }
    state.categories.push(category)
    return send(res, 201, category)
  }
  let match = path.match(/^\/api\/categories\/([^/]+)$/)
  if (match) {
    const category = state.categories.find((c) => c.id === match[1])
    if (!category) return fail(res, 404, 'Category not found')
    // Other can only get an emoji and a limit.
    const onlyEmoji = method === 'PATCH' && Object.keys(body).every((k) => k === 'emoji' || k === 'limitPaise')
    if (category.type === null && !onlyEmoji) return fail(res, 409, 'This category cannot be changed')
    if (body.limitPaise !== undefined && body.limitPaise !== 0 && !(body.limitPaise >= 100 && body.limitPaise <= 10_000_000_000)) {
      return fail(res, 400, 'Limit must be between ₹1 and ₹10,00,00,000')
    }
    if (body.emoji !== undefined) category.emoji = body.emoji || null
    if (body.limitPaise !== undefined) category.limitPaise = body.limitPaise || null
    if (method === 'DELETE') {
      if (state.expenses.some((e) => e.categoryId === category.id)) {
        return fail(res, 409, 'This category has expenses.')
      }
      if (state.recurring.some((r) => r.categoryId === category.id)) {
        return fail(res, 409, 'A recurring expense uses this category.')
      }
      state.categories = state.categories.filter((c) => c !== category)
      return send(res, 204)
    }
    if (body.name !== undefined) {
      if (state.categories.some((c) => c !== category && c.name.toLowerCase() === body.name.toLowerCase())) {
        return fail(res, 409, 'A category with this name already exists')
      }
      category.name = body.name
    }
    if (body.type !== undefined) category.type = body.type
    if (body.archived !== undefined) category.archived = body.archived
    return send(res, 200, category)
  }

  if (path === '/api/expenses' && method === 'GET') {
    const page = Number(url.searchParams.get('page') ?? 0)
    const size = Number(url.searchParams.get('size') ?? 20)
    const matching = filtered(url.searchParams).sort(
      (a, b) => b.expenseDate.localeCompare(a.expenseDate) || b.createdOrder - a.createdOrder,
    )
    const items = matching.slice(page * size, page * size + size)
    const dates = [...new Set(items.map((e) => e.expenseDate))]
    const sum = (list) => list.reduce((total, e) => total + e.amountPaise, 0)
    return send(res, 200, {
      items: items.map(publicExpense),
      page,
      size,
      totalItems: matching.length,
      totalPages: Math.ceil(matching.length / size),
      totalPaise: items.length ? sum(matching) : 0,
      dayTotals: dates.map((date) => ({ date, totalPaise: sum(matching.filter((e) => e.expenseDate === date)) })),
    })
  }
  if (path === '/api/expenses/export' && method === 'GET') {
    const from = url.searchParams.get('from')
    const to = url.searchParams.get('to')
    const names = new Map(state.categories.map((c) => [c.id, c.name]))
    const labels = { NEED: 'Need', WANT: 'Want', INVESTMENT: 'Investment' }
    const field = (v) => (/[",\r\n]/.test(v) ? `"${v.replaceAll('"', '""')}"` : v)
    const rows = filtered(url.searchParams)
      .sort((a, b) => a.expenseDate.localeCompare(b.expenseDate) || a.createdOrder - b.createdOrder)
      .map((e) =>
        [
          e.expenseDate,
          field(e.description),
          field(names.get(e.categoryId)),
          labels[e.type],
          (e.amountPaise / 100).toFixed(2),
        ].join(','),
      )
    const filename = from || to ? `fifty30-expenses-${from ?? 'start'}-to-${to ?? 'today'}.csv` : 'fifty30-expenses.csv'
    res.writeHead(200, {
      'content-type': 'text/csv; charset=UTF-8',
      'content-disposition': `attachment; filename="${filename}"`,
    })
    return res.end('\uFEFF' + ['Date,Description,Category,Type,Amount (INR)', ...rows].map((r) => r + '\r\n').join(''))
  }
  // Smart add, simplified: "word amount" pieces; known words get a category.
  // Saving goals, like the server with pay day 25 simplified to one cycle per calendar month.
  const goalView = (g) => {
    const remaining = Math.max(0, g.targetPaise - g.savedPaise)
    const [y1, m1] = today().split('-').map(Number)
    const [y2, m2] = g.targetDate.split('-').map(Number)
    const left = Math.max(1, (y2 - y1) * 12 + (m2 - m1) + 1)
    const status = g.droppedAt
      ? 'DROPPED'
      : remaining === 0 || g.completedAt
        ? 'DONE'
        : g.targetDate < today()
          ? 'PAST_DUE'
          : 'ACTIVE'
    return {
      ...g,
      remainingPaise: remaining,
      cyclesLeft: status === 'ACTIVE' ? left : 0,
      perCyclePaise: status === 'ACTIVE' ? Math.ceil(remaining / left / 100) * 100 : status === 'PAST_DUE' ? remaining : 0,
      percent: Math.min(100, Math.floor((g.savedPaise * 100) / g.targetPaise)),
      status,
      priority: g.priority ?? 'MEDIUM',
      horizon: g.horizon ?? (g.targetDate > addDays(today(), 365) ? 'LONG' : 'SHORT'),
      horizonChosen: Boolean(g.horizon),
      plannedPaise: g.plannedPaise ?? null,
      plannedDate: g.plannedPaise ? monthEnd(Math.ceil(remaining / g.plannedPaise)) : null,
      droppedAt: g.droppedAt ?? null,
      completedAt: g.completedAt ?? null,
    }
  }
  // The last day of the n-th month from this one (1 = this month), like the end of a pay cycle.
  function monthEnd(n) {
    const [y, m] = today().split('-').map(Number)
    return new Date(Date.UTC(y, m - 1 + n, 0)).toISOString().slice(0, 10)
  }
  const RANK = { HIGH: 0, MEDIUM: 1, LOW: 2 }
  const goalFields = (b) => {
    const name = String(b.name ?? '').trim()
    if (!name) return 'Name is required'
    if (!(b.targetPaise >= 1)) return 'Target must be between ₹0.01 and ₹10,00,00,000'
    if (!b.targetDate && !b.plannedPaise) return 'Choose a date, or how much you can put aside each cycle'
    return null
  }
  // Without a date, the plan sets it.
  const goalFrom = (b, id) => ({
    id,
    name: String(b.name).trim(),
    targetPaise: b.targetPaise,
    savedPaise: b.savedPaise ?? 0,
    targetDate: b.targetDate || monthEnd(Math.ceil((b.targetPaise - (b.savedPaise ?? 0)) / b.plannedPaise)),
    priority: b.priority ?? 'MEDIUM',
    horizon: b.horizon ?? null,
    plannedPaise: b.plannedPaise ?? null,
  })
  if (path === '/api/goals/preview' && method === 'POST') {
    const draft = { ...body, name: body.name || 'This goal' }
    const problem = goalFields(draft)
    if (problem) return fail(res, 400, problem)
    const goal = goalFrom(draft, body.id ?? 'preview')
    const views = assessGoals([...state.goals.filter((g) => g.id !== goal.id), goal])
    return send(res, 200, views.find((g) => g.id === goal.id))
  }
  // Like the server's assess(): the savings plan goes to the soonest goal first.
  function assessGoals(goals = state.goals) {
    const cycle = currentCycle()
    const plan = cycle.savingsPaise
    const views = goals.map(goalView)
    const order = views
      .filter((g) => g.status === 'ACTIVE' || g.status === 'PAST_DUE')
      .sort((a, b) => RANK[a.priority] - RANK[b.priority] || a.targetDate.localeCompare(b.targetDate))
    let left = plan
    let before = 0
    for (const g of order) {
      const fromSavings = Math.min(g.perCyclePaise, left)
      left -= fromSavings
      g.fit = g.perCyclePaise <= fromSavings ? 'FITS' : g.perCyclePaise <= fromSavings + cycle.wantsPaise / 2 ? 'STRETCH' : 'OUT_OF_REACH'
      g.fromSavingsPaise = fromSavings
      g.incomePercent = Math.round((g.perCyclePaise * 100) / cycle.salaryPaise)
      before += g.remainingPaise
      const cycles = Math.ceil(before / plan)
      g.realisticCycles = cycles
      g.realisticDate = monthEnd(cycles)
    }
    for (const g of views) {
      if (g.status === 'DONE') Object.assign(g, { fit: null, fromSavingsPaise: 0, incomePercent: 0, realisticDate: null, realisticCycles: 0 })
    }
    return views
  }
  if (path === '/api/goals' && method === 'GET') {
    const goals = assessGoals()
    return send(res, 200, {
      goals,
      perCyclePaise: goals.reduce((t, g) => t + g.perCyclePaise, 0),
      plannedSavingsPaise: currentCycle().savingsPaise,
      averageSavedPaise: null,
      incomePaise: currentCycle().salaryPaise,
      wantsPlanPaise: currentCycle().wantsPaise,
    })
  }
  if (path === '/api/goals' && method === 'POST') {
    const problem = goalFields(body)
    if (problem) return fail(res, 400, problem)
    const goal = goalFrom(body, state.id('g'))
    state.goals.push(goal)
    if (goal.savedPaise > 0) goal.history = [{ amountPaise: goal.savedPaise, kind: 'START', createdAt: new Date().toISOString() }]
    return send(res, 201, assessGoals().find((g) => g.id === goal.id))
  }
  if (path === '/api/goals/coach') {
    const goals = state.goals.map(goalView).filter((g) => g.status !== 'DONE')
    if (goals.length === 0) return fail(res, 409, 'Add a goal first')
    const g = goals[0]
    return send(res, 200, {
      lines: [`Put aside ₹${(g.perCyclePaise / 100).toLocaleString('en-IN')} each pay cycle to reach ${g.name}.`],
      usedAi: false,
    })
  }
  if (path === '/api/goals/put-aside-all' && method === 'POST') {
    if (!(body.amountPaise >= 1)) return fail(res, 400, 'Amount must be between ₹0.01 and ₹10,00,00,000')
    const order = assessGoals()
      .filter((g) => (g.status === 'ACTIVE' || g.status === 'PAST_DUE') && g.perCyclePaise > 0)
      .sort((a, b) => RANK[a.priority] - RANK[b.priority] || a.targetDate.localeCompare(b.targetDate))
    if (order.length === 0) return fail(res, 409, 'No goal is waiting for money')
    let left = body.amountPaise
    const added = []
    for (const g of order) {
      const share = Math.min(g.perCyclePaise, g.remainingPaise, left)
      if (share <= 0) break
      const goal = state.goals.find((x) => x.id === g.id)
      goal.savedPaise += share
      ;(goal.history ??= []).unshift({ amountPaise: share, kind: 'ADD', createdAt: new Date().toISOString() })
      added.push({ id: g.id, name: g.name, amountPaise: share })
      left -= share
    }
    const goals = assessGoals()
    return send(res, 200, {
      added,
      overview: {
        goals,
        perCyclePaise: goals.reduce((t, g) => t + g.perCyclePaise, 0),
        plannedSavingsPaise: currentCycle().savingsPaise,
        averageSavedPaise: null,
        incomePaise: currentCycle().salaryPaise,
        wantsPlanPaise: currentCycle().wantsPaise,
      },
    })
  }
  match = path.match(/^\/api\/goals\/([^/]+)(\/add|\/history|\/withdraw|\/drop|\/bought|\/restore)?$/)
  if (match) {
    const goal = state.goals.find((g) => g.id === match[1])
    if (!goal) return fail(res, 404, 'Goal not found')
    const note = (amountPaise, kind) => {
      if (amountPaise !== 0) (goal.history ??= []).unshift({ amountPaise, kind, createdAt: new Date().toISOString() })
    }
    if (match[2] === '/history') return send(res, 200, goal.history ?? [])
    const one = () => send(res, 200, assessGoals().find((g) => g.id === goal.id))
    if (match[2] === '/withdraw') {
      if (body.amountPaise > goal.savedPaise) return fail(res, 400, 'That is more than this goal has saved')
      goal.savedPaise -= body.amountPaise
      note(-body.amountPaise, 'WITHDRAW')
      return one()
    }
    if (match[2] === '/drop') {
      goal.droppedAt = new Date().toISOString()
      return one()
    }
    if (match[2] === '/bought') {
      goal.completedAt = new Date().toISOString()
      goal.droppedAt = null
      return one()
    }
    if (match[2] === '/restore') {
      goal.droppedAt = null
      goal.completedAt = null
      return one()
    }
    if (match[2] === '/add' && goal.droppedAt) return fail(res, 409, 'This goal is dropped. Restore it first')
    if (match[2] && method === 'POST') {
      goal.savedPaise += body.amountPaise
      note(body.amountPaise, 'ADD')
      return send(res, 200, assessGoals().find((g) => g.id === goal.id))
    }
    if (method === 'PUT') {
      const problem = goalFields(body)
      if (problem) return fail(res, 400, problem)
      const before = goal.savedPaise
      const history = goal.history
      Object.assign(goal, goalFrom(body, goal.id), { history, droppedAt: goal.droppedAt, completedAt: goal.completedAt })
      note(goal.savedPaise - before, 'EDIT')
      return send(res, 200, assessGoals().find((g) => g.id === goal.id))
    }
    if (method === 'DELETE') {
      state.goals = state.goals.filter((g) => g !== goal)
      return send(res, 204)
    }
  }
  if (path === '/api/ask' && method === 'POST') {
    // Like the server with an AI that understands "<word> this month" as a search in this cycle.
    const question = String(body.question ?? '').trim()
    if (!question) return fail(res, 400, 'Question is required')
    const match = question.toLowerCase().match(/on (\w+) this month/)
    if (/money go/i.test(question)) {
      // A breakdown by category of this cycle's needs and wants.
      const cycle = currentCycle()
      const byName = new Map()
      for (const e of state.expenses.filter((x) => x.expenseDate >= cycle.periodStart && x.type !== 'INVESTMENT')) {
        const name = state.categories.find((c) => c.id === e.categoryId).name
        byName.set(name, (byName.get(name) ?? 0) + e.amountPaise)
      }
      const breakdown = [...byName].map(([label, totalPaise]) => ({ label, totalPaise, count: 1 }))
        .sort((x, y) => y.totalPaise - x.totalPaise)
      const total = breakdown.reduce((t, p) => t + p.totalPaise, 0)
      return send(res, 200, {
        answer: `You spent ₹${(total / 100).toLocaleString('en-IN')} on needs and wants this cycle.`,
        message: null,
        filter: { from: cycle.periodStart, to: today(), categoryId: null, type: null, search: null },
        totalPaise: total,
        count: breakdown.length,
        breakdown,
        usedAi: true,
      })
    }
    if (!match) {
      return send(res, 200, {
        answer: null,
        message: 'Couldn\'t turn that into a search. Try "How much did I spend on Swiggy this month?"',
        filter: null, totalPaise: 0, count: 0, breakdown: [], usedAi: true,
      })
    }
    const cycle = currentCycle()
    const found = state.expenses.filter(
      (e) => e.expenseDate >= cycle.periodStart && e.expenseDate <= today() && e.description.toLowerCase().includes(match[1]),
    )
    const total = found.reduce((t, e) => t + e.amountPaise, 0)
    return send(res, 200, {
      answer: `You spent ₹${(total / 100).toLocaleString('en-IN')} on "${match[1]}", across ${found.length} expenses.`,
      message: null,
      filter: { from: cycle.periodStart, to: today(), categoryId: null, type: null, search: match[1] },
      totalPaise: total,
      count: found.length,
      breakdown: [],
      usedAi: true,
    })
  }
  if (path === '/api/smart-add/image' && method === 'POST') {
    // Like the server with a vision model that reads every picture as one restaurant bill.
    if (!body.multipart || !body.multipart.includes('name="image"')) return fail(res, 400, 'Choose a picture')
    return send(res, 200, {
      drafts: [
        {
          amountPaise: 124_050,
          description: 'Toit Brewpub',
          expenseDate: today(),
          categoryId: state.categories.find((c) => c.name === 'Dining').id,
          type: null,
          usedAi: true,
        },
      ],
      message: null,
    })
  }
  // The report as a PDF: a tiny valid file is enough for the browser test.
  if (path === '/api/cycles/report/pdf' && method === 'GET') {
    res.writeHead(200, { 'content-type': 'application/pdf', 'content-disposition': 'attachment; filename="fifty30-report.pdf"' })
    return res.end('%PDF-1.4\n%%EOF\n')
  }
  // Net worth, like NetWorthService: the typed balance moved by expenses paid from the account since.
  const owes = (kind) => ['CREDIT_CARD', 'LOAN', 'OTHER_LOAN'].includes(kind)
  const accountView = (a) => {
    const spent = state.expenses
      .filter((e) => e.accountId === a.id && e.seq > a.typedSeq)
      .reduce((t, e) => t + e.amountPaise + state.shares.filter((s) => s.expenseId === e.id).reduce((u, s) => u + s.amountPaise, 0), 0)
    return {
      id: a.id,
      name: a.name,
      kind: a.kind,
      liability: owes(a.kind),
      balancePaise: owes(a.kind) ? a.typedPaise + spent : a.typedPaise - spent,
      typedPaise: a.typedPaise,
      typedOn: a.typedOn,
      spentSincePaise: spent,
    }
  }
  if (path === '/api/net-worth' && method === 'GET') {
    const accounts = state.accounts.map(accountView)
    const assets = accounts.filter((a) => !a.liability).reduce((t, a) => t + a.balancePaise, 0)
    const liabilities = accounts.filter((a) => a.liability).reduce((t, a) => t + a.balancePaise, 0)
    const friendsOwe = state.friends.reduce((t, f) => {
      const o =
        state.shares.filter((x) => x.friendId === f.id).reduce((u, x) => u + x.amountPaise, 0) -
        state.friendPayments.filter((x) => x.friendId === f.id).reduce((u, x) => u + x.amountPaise, 0)
      return t + Math.max(0, o)
    }, 0)
    const net = assets + friendsOwe - liabilities
    return send(res, 200, {
      netWorthPaise: net,
      assetsPaise: assets,
      liabilitiesPaise: liabilities,
      friendsOwePaise: friendsOwe,
      accounts,
      history: accounts.length ? [{ month: today().slice(0, 7), netWorthPaise: net }] : [],
    })
  }
  if (path === '/api/accounts' && method === 'POST') {
    if (!String(body.name ?? '').trim()) return fail(res, 400, 'Name is required')
    if (state.accounts.some((a) => a.name.toLowerCase() === body.name.trim().toLowerCase())) {
      return fail(res, 409, 'You already have an account with that name')
    }
    const account = { id: state.id('a'), name: body.name.trim(), kind: body.kind, typedPaise: body.balancePaise, typedOn: today(), typedSeq: state.seq() }
    state.accounts.push(account)
    return send(res, 201, accountView(account))
  }
  match = path.match(/^\/api\/accounts\/([^/]+)$/)
  if (match) {
    const account = state.accounts.find((a) => a.id === match[1])
    if (!account) return fail(res, 404, 'Account not found')
    if (method === 'DELETE') {
      state.accounts = state.accounts.filter((a) => a !== account)
      for (const e of state.expenses) if (e.accountId === account.id) e.accountId = null
      return send(res, 204)
    }
    const now = accountView(account)
    account.name = body.name.trim()
    if (body.balancePaise !== now.balancePaise || body.kind !== account.kind) {
      Object.assign(account, { typedPaise: body.balancePaise, typedOn: today(), typedSeq: state.seq() })
    }
    account.kind = body.kind
    return send(res, 200, accountView(account))
  }

  // Friends and splits, like FriendService.
  const owed = (f) =>
    state.shares.filter((s) => s.friendId === f.id).reduce((t, s) => t + s.amountPaise, 0) -
    state.friendPayments.filter((p) => p.friendId === f.id).reduce((t, p) => t + p.amountPaise, 0)
  const friendView = (f) => ({ id: f.id, name: f.name, owedPaise: owed(f) })
  if (path === '/api/friends' && method === 'GET') {
    return send(
      res,
      200,
      state.friends.map(friendView).sort((a, b) => b.owedPaise - a.owedPaise || a.name.localeCompare(b.name)),
    )
  }
  if (path === '/api/friends' && method === 'POST') {
    const name = String(body.name ?? '').replace(/\s+/g, ' ').trim()
    if (!name) return fail(res, 400, 'Name is required')
    if (state.friends.some((f) => f.name.toLowerCase() === name.toLowerCase())) {
      return fail(res, 409, 'You already have a friend with that name')
    }
    const friend = { id: state.id('f'), name }
    state.friends.push(friend)
    return send(res, 201, friendView(friend))
  }
  match = path.match(/^\/api\/friends\/([^/]+)(\/history|\/settle)?$/)
  if (match) {
    const friend = state.friends.find((f) => f.id === match[1])
    if (!friend) return fail(res, 404, 'Friend not found')
    if (match[2] === '/history') {
      const entries = [
        ...state.shares
          .filter((s) => s.friendId === friend.id)
          .map((s) => {
            const e = state.expenses.find((x) => x.id === s.expenseId)
            return { kind: 'SHARE', date: e.expenseDate, description: e.description, amountPaise: s.amountPaise, expenseId: e.id }
          }),
        ...state.friendPayments
          .filter((p) => p.friendId === friend.id)
          .map((p) => ({ kind: 'PAID', date: p.paidOn, description: null, amountPaise: p.amountPaise, expenseId: null })),
      ].sort((a, b) => b.date.localeCompare(a.date))
      return send(res, 200, { friend: friendView(friend), entries })
    }
    if (match[2] === '/settle') {
      const left = owed(friend)
      if (left <= 0) return fail(res, 409, 'Nothing to settle')
      const amount = body.amountPaise ?? left
      if (amount < 1 || amount > left) return fail(res, 400, 'Amount must be between ₹0.01 and what they owe')
      state.friendPayments.push({ friendId: friend.id, amountPaise: amount, paidOn: today() })
      return send(res, 200, friendView(friend))
    }
    if (method === 'DELETE') {
      if (owed(friend) !== 0) return fail(res, 409, 'Settle up first: they still owe you money')
      state.friends = state.friends.filter((f) => f !== friend)
      state.shares = state.shares.filter((s) => s.friendId !== friend.id)
      return send(res, 204)
    }
  }
  match = path.match(/^\/api\/expenses\/([^/]+)\/split$/)
  if (match) {
    const expense = state.expenses.find((e) => e.id === match[1])
    if (!expense) return fail(res, 404, 'Expense not found')
    const mine = () => state.shares.filter((s) => s.expenseId === expense.id)
    const total = expense.amountPaise + mine().reduce((t, s) => t + s.amountPaise, 0)
    if (method === 'GET') {
      return send(res, 200, {
        expenseId: expense.id,
        totalPaise: total,
        yourPaise: expense.amountPaise,
        shares: mine().map((s) => ({
          friendId: s.friendId,
          name: state.friends.find((f) => f.id === s.friendId).name,
          amountPaise: s.amountPaise,
        })),
      })
    }
    const wanted = Array.isArray(body.shares) ? body.shares : []
    const shared = wanted.reduce((t, s) => t + s.amountPaise, 0)
    if (wanted.some((s) => !(s.amountPaise >= 1))) return fail(res, 400, 'Each share must be at least ₹0.01')
    if (total - shared < 1) return fail(res, 400, 'Leave some of it as your share: the shares add up to the whole amount')
    state.shares = state.shares.filter((s) => s.expenseId !== expense.id)
    for (const s of wanted) state.shares.push({ expenseId: expense.id, friendId: s.friendId, amountPaise: s.amountPaise })
    expense.amountPaise = total - shared
    return send(res, 200, publicExpense(expense))
  }

  // CSV import, like the server: history first, then a few known merchants; duplicates by day, amount and text.
  if (path === '/api/expenses/import/preview' || path === '/api/expenses/import') {
    const rows = Array.isArray(body.rows) ? body.rows : []
    if (rows.length === 0) return fail(res, 400, 'Add at least one row')
    if (rows.length > 1000) return fail(res, 400, 'At most 1000 rows at a time')
    const key = (date, amount, text) => `${date}|${amount}|${String(text).trim().toLowerCase()}`
    const logged = new Set(state.expenses.map((e) => key(e.expenseDate, e.amountPaise, e.description)))
    if (path.endsWith('/preview')) {
      const known = { zomato: 'Dining', swiggy: 'Dining', blinkit: 'Groceries', uber: 'Transport', netflix: 'Subscriptions' }
      const seen = new Set()
      return send(res, 200, {
        rows: rows.map((r) => {
          const description = String(r.description).replace(/\s+/g, ' ').trim()
          const k = key(r.date, r.amountPaise, description)
          const duplicate = logged.has(k) || seen.has(k)
          seen.add(k)
          const past = [...state.expenses]
            .reverse()
            .find((e) => e.description.toLowerCase() === description.toLowerCase())
          const word = Object.keys(known).find((w) => new RegExp(`(^|[^a-z])${w}([^a-z]|$)`, 'i').test(description))
          const category =
            (past && state.categories.find((c) => c.id === past.categoryId && c.type !== null && !c.archived)) ||
            (word && state.categories.find((c) => c.name === known[word]))
          return {
            date: r.date,
            description,
            amountPaise: r.amountPaise,
            categoryId: category ? category.id : null,
            type: category ? category.type : null,
            duplicate,
          }
        }),
      })
    }
    let added = 0
    let skipped = 0
    for (const r of rows) {
      if (r.date > today()) return fail(res, 400, 'Date cannot be in the future')
      const category = state.categories.find((c) => c.id === r.categoryId)
      if (!category) return fail(res, 404, 'Category not found')
      if (category.type === null && !r.type) return fail(res, 400, 'Type is required for this category')
    }
    for (const r of rows) {
      const k = key(r.date, r.amountPaise, r.description)
      if (logged.has(k)) {
        skipped++
        continue
      }
      logged.add(k)
      addExpense(res, { amountPaise: r.amountPaise, categoryId: r.categoryId, description: r.description, expenseDate: r.date, type: r.type })
      added++
    }
    return send(res, 200, { added, skipped })
  }
  if (path === '/api/smart-add/read') {
    const text = String(body.text ?? '').trim()
    if (!text) return fail(res, 400, 'Text is required')
    if (/credited/i.test(text)) return send(res, 200, { drafts: [], message: "Money coming in isn't an expense, so there's nothing to add." })
    const known = { chai: 'Dining', zomato: 'Dining', rent: 'Rent', groceries: 'Groceries' }
    const drafts = []
    for (const piece of text.split(/[,\n]+/)) {
      const m = piece.match(/([a-z][a-z ]*?)\s*(?:rs\.?|₹)?\s*(\d+(?:\.\d{1,2})?)/i)
      if (!m) continue
      const word = m[1].trim().toLowerCase()
      const name = known[word]
      drafts.push({
        amountPaise: Math.round(Number(m[2]) * 100),
        description: word.charAt(0).toUpperCase() + word.slice(1),
        expenseDate: today(),
        categoryId: name ? state.categories.find((c) => c.name === name).id : null,
        type: null,
        usedAi: false,
        paymentMethod: /\b(upi|gpay|phonepe|paytm)\b/i.test(text) ? 'UPI' : /\bcard\b/i.test(text) ? 'CARD' : null,
        // Like the server: spoken "254 groceries" may have been "250 for groceries".
        alternativeAmountPaise:
          body.spoken === true && /\d+[42]\s+[a-z]/i.test(piece) && !/\d\s+(for|to)\b/i.test(piece)
            ? Math.floor(Number(m[2]) / 10) * 1000
            : null,
      })
    }
    return send(res, 200, { drafts, message: drafts.length ? null : 'Couldn\'t find an amount. Try something like "Chai 40".' })
  }
  if (path === '/api/expenses' && method === 'POST') {
    const expense = addExpense(res, body)
    return expense && send(res, 201, publicExpense(expense))
  }
  match = path.match(/^\/api\/expenses\/([^/]+)$/)
  if (match) {
    const expense = state.expenses.find((e) => e.id === match[1])
    if (!expense) return fail(res, 404, 'Expense not found')
    if (method === 'DELETE') {
      state.expenses = state.expenses.filter((e) => e !== expense)
      return send(res, 204)
    }
    const category = state.categories.find((c) => c.id === body.categoryId)
    if (!category) return fail(res, 404, 'Category not found')
    if (category.type === null && !body.type) return fail(res, 400, 'Type is required for this category')
    if (category.type !== null && body.type) return fail(res, 400, 'Type must not be sent for this category')
    if (category.archived && category.id !== expense.categoryId) return fail(res, 409, 'This category is archived')
    Object.assign(expense, {
      categoryId: category.id,
      type: category.type ?? body.type,
      amountPaise: body.amountPaise,
      expenseDate: body.expenseDate,
      description: body.description,
      // PUT replaces it: left out clears it.
      paymentMethod: body.paymentMethod ?? null,
      accountId: body.accountId ?? null,
    })
    return send(res, 200, publicExpense(expense))
  }

  if (path === '/api/recurring-expenses/suggestions') {
    // Like the server, simplified: the same description in 3+ months, not recurring or dismissed.
    const skip = new Set([...state.dismissedSuggestions, ...state.recurring.map((r) => r.description.toLowerCase())])
    const groups = new Map()
    for (const e of state.expenses) {
      const key = e.description.trim().toLowerCase()
      if (!skip.has(key)) groups.set(key, [...(groups.get(key) ?? []), e])
    }
    const found = []
    for (const group of groups.values()) {
      const months = new Set(group.map((e) => e.expenseDate.slice(0, 7)))
      if (months.size < 3 || group.length > months.size + 1) continue
      const latest = [...group].sort((a, b) => a.expenseDate.localeCompare(b.expenseDate)).at(-1)
      found.push({
        description: latest.description,
        amountPaise: latest.amountPaise,
        categoryId: latest.categoryId,
        type: latest.type,
        dayOfMonth: Number(latest.expenseDate.slice(8)),
        timesSeen: group.length,
        lastDate: latest.expenseDate,
      })
    }
    return send(res, 200, found.sort((a, b) => b.amountPaise - a.amountPaise))
  }
  if (path === '/api/recurring-expenses/suggestions/dismiss' && method === 'POST') {
    const key = String(body.description ?? '').trim().toLowerCase()
    if (!key) return fail(res, 400, 'Description is required')
    state.dismissedSuggestions.push(key)
    return send(res, 204)
  }
  if (path === '/api/recurring-expenses' && method === 'GET') {
    const sorted = state.recurring
      .map(recurringView)
      .sort((a, b) => Number(b.due) - Number(a.due) || a.nextDueDate.localeCompare(b.nextDueDate))
    return send(res, 200, sorted)
  }
  if (path === '/api/recurring-expenses' && method === 'POST') {
    const category = state.categories.find((c) => c.id === body.categoryId)
    if (!category) return fail(res, 404, 'Category not found')
    if (category.type === null && !body.type) return fail(res, 400, 'Type is required for this category')
    const schedule = scheduleOf(body)
    const recurring = {
      id: state.id('r'),
      categoryId: category.id,
      type: category.type === null ? body.type : null,
      amountPaise: body.amountPaise,
      description: body.description.trim(),
      ...schedule,
      nextDueDate: ruleFirstOnOrAfter(schedule, today()),
      paused: false,
    }
    state.recurring.push(recurring)
    return send(res, 201, recurringView(recurring))
  }
  match = path.match(/^\/api\/recurring-expenses\/([^/]+)(?:\/(confirm|skip))?$/)
  if (match) {
    const recurring = state.recurring.find((r) => r.id === match[1])
    if (!recurring) return fail(res, 404, 'Recurring expense not found')
    const action = match[2]
    if (action) {
      if (body.dueDate !== recurring.nextDueDate) return fail(res, 409, 'This payment was already handled')
      if (recurring.paused) return fail(res, 409, 'This recurring expense is paused')
      if (body.dueDate > today()) return fail(res, 409, 'This payment is not due yet')
      let expense = null
      if (action === 'confirm') {
        expense = addExpense(res, {
          categoryId: recurring.categoryId,
          type: recurring.type,
          amountPaise: body.amountPaise,
          expenseDate: body.expenseDate ?? body.dueDate,
          description: recurring.description,
        })
        if (!expense) return
      }
      recurring.nextDueDate = ruleFollowing(recurring, recurring.nextDueDate)
      return action === 'confirm'
        ? send(res, 201, { expense: publicExpense(expense), recurring: recurringView(recurring) })
        : send(res, 200, recurringView(recurring))
    }
    if (method === 'DELETE') {
      state.recurring = state.recurring.filter((r) => r !== recurring)
      return send(res, 204)
    }
    const category = state.categories.find((c) => c.id === body.categoryId)
    if (!category) return fail(res, 404, 'Category not found')
    const schedule = scheduleOf(body)
    if (schedule.frequency !== recurring.frequency) {
      recurring.nextDueDate = ruleFirstOnOrAfter(schedule, today())
    } else if (
      schedule.dayOfMonth !== recurring.dayOfMonth ||
      schedule.dayOfWeek !== recurring.dayOfWeek ||
      schedule.monthOfYear !== recurring.monthOfYear
    ) {
      recurring.nextDueDate = ruleInSamePeriod(schedule, recurring.nextDueDate)
    }
    if (recurring.paused && !body.paused && recurring.nextDueDate < today()) {
      recurring.nextDueDate = ruleFirstOnOrAfter(schedule, today())
    }
    Object.assign(recurring, {
      categoryId: category.id,
      type: category.type === null ? body.type : null,
      amountPaise: body.amountPaise,
      description: body.description.trim(),
      ...schedule,
      paused: body.paused,
    })
    return send(res, 200, recurringView(recurring))
  }

  fail(res, 404, 'Not found')
}

http
  .createServer((req, res) => {
    let raw = ''
    req.on('data', (chunk) => (raw += chunk))
    req.on('end', () => {
      try {
        // Smart add's photo comes as multipart form data: kept as text for the handler.
        const multipart = (req.headers['content-type'] ?? '').startsWith('multipart/form-data')
        handle(req, res, multipart ? { multipart: raw } : raw ? JSON.parse(raw) : {})
      } catch (error) {
        console.error(error)
        send(res, 500, { error: 'Internal Server Error', message: 'Mock API error' })
      }
    })
  })
  .listen(PORT, () => console.log(`Mock API on http://localhost:${PORT}`))

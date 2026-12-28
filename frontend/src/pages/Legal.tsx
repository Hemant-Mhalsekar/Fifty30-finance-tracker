import type { ReactNode } from 'react'
import { CONTACT_EMAIL, LEGAL_PAGES, LEGAL_UPDATED, type LegalPath } from '../legal'

// The public pages: privacy, terms, deleting an account, and contact. They open without signing in
// (and while the server is asleep: nothing here needs it), from the website's footer and from
// Settings → About in the app. Keep every statement true of the code; change them together.

const Mail = () => <a href={`mailto:${CONTACT_EMAIL}`}>{CONTACT_EMAIL}</a>

function Page({ title, children }: { title: string; children: ReactNode }) {
  return (
    <article className="card legal">
      <h1>{title}</h1>
      <p className="muted">Last updated {LEGAL_UPDATED}</p>
      {children}
    </article>
  )
}

function Privacy() {
  return (
    <Page title="Privacy policy">
      <p>
        Fifty30 is a free budgeting app (a website and an Android app) made and run by Hemant Mhalsekar in India. This
        page says what it keeps about you, why, who else handles it, and how to get it deleted. Questions: <Mail />.
      </p>

      <h2>What Fifty30 keeps</h2>
      <ul>
        <li>
          <strong>Your account:</strong> email address, name (if you give one), and your password, stored only as a
          one-way hash.
        </li>
        <li>
          <strong>Your budget:</strong> take-home salary, bonus, pay day, split, savings you had before, each pay cycle,
          and the expenses you log (amount, category, description, date, and optionally how you paid).
        </li>
        <li>
          <strong>What you add to it:</strong> categories and their limits, recurring payments, saving goals and what
          you put aside, friends' names and what they owe you, and account balances for net worth.
        </li>
        <li>
          <strong>To keep you signed in and send notifications:</strong> sign-in tokens (stored as hashes), and, if you
          turn on notifications in the app, your phone's notification token and a log of which reminders were sent so
          none is sent twice.
        </li>
      </ul>
      <p>
        Fifty30 does not use ads, analytics or tracking, does not sell or share your data for marketing, and has no bank
        connection: it only knows what you enter.
      </p>

      <h2>What stays on your phone or in your browser</h2>
      <ul>
        <li>
          <strong>Catching payments</strong> (Android, off until you turn it on): Fifty30 reads notifications from SMS,
          UPI and bank apps and, if you turn on "Read bank SMS directly", SMS from bank senders. This happens on the
          phone. Everything that isn't a payment going out is ignored immediately. A payment it finds is kept on the
          phone for up to 7 days so you can add it, and nothing is sent to Fifty30's server unless you tap Add.
        </li>
        <li>
          <strong>Importing a statement:</strong> the CSV file is read on your device; only the rows you choose to
          import are sent.
        </li>
        <li>
          <strong>Settings on this device:</strong> theme, hidden amounts and similar choices; and in the app, expenses
          waiting to be sent while offline.
        </li>
      </ul>

      <h2>Why it's used</h2>
      <p>
        Only to run the app for you: work out your budget, reports and goals, sign you in, send the notifications you
        chose, reset your password, and keep the service secure (for example, limiting repeated sign-in attempts). Your
        data is used because you asked Fifty30 to do this when you signed up; you can stop at any time by deleting your
        account.
      </p>

      <h2>Who else handles it</h2>
      <p>Fifty30 uses these services to run. They may store or process data outside India.</p>
      <ul>
        <li>
          <strong>Supabase</strong> stores the database. <strong>Render</strong> runs the server.{' '}
          <strong>Vercel</strong> serves the website.
        </li>
        <li>
          <strong>Google Firebase Cloud Messaging</strong> delivers push notifications to the app.
        </li>
        <li>
          <strong>An email service (Brevo)</strong> sends password-reset emails to your address.
        </li>
        <li>
          <strong>An AI service (NVIDIA's API)</strong>, only for the AI features: Smart add sends the line you type,
          say or paste with account, card, phone and reference numbers masked first, or a shrunk photo of a bill, which
          is read once and not stored. Ask Fifty30 sends your question. Report highlights and goal tips send figures
          Fifty30 has worked out, such as amounts and category and goal names. Your email and name are never sent.
        </li>
        <li>
          <strong>Sentry</strong> receives error reports so bugs can be fixed, without your IP address, cookies, request
          contents or form values.
        </li>
      </ul>
      <p>Server logs never contain what you send, your sign-in tokens or your email.</p>

      <h2>How long it's kept</h2>
      <p>
        As long as you have an account. When you delete it, everything goes after a 7-day grace period (see{' '}
        <a href="/delete-account">Delete your account</a>). Copies may remain in the hosting providers' backups for a
        short time after that before they are overwritten. Password-reset links expire after 30 minutes.
      </p>

      <h2>Your rights</h2>
      <p>
        You can see and change your data in the app at any time, download your expenses as CSV, start over with Reset
        data, or delete your account. You can also email <Mail /> to ask what is held about you, to correct it, to have
        it deleted, or with a complaint, and you will get a reply within 30 days. If you're not satisfied, you can
        complain to the Data Protection Board of India.
      </p>

      <h2>Security</h2>
      <p>
        Data travels encrypted (HTTPS), passwords and sign-in tokens are stored as hashes, each person's data is kept
        apart in every query, and the database has row-level security on. No system is perfectly secure; if a breach
        ever affects your data, you'll be told by email.
      </p>

      <h2>Children</h2>
      <p>Fifty30 is for people aged 18 and over.</p>

      <h2>Changes</h2>
      <p>If this policy changes in a way that matters, the app will say so before the change applies.</p>
    </Page>
  )
}

function Terms() {
  return (
    <Page title="Terms of use">
      <p>
        By creating an account or using Fifty30 you agree to these terms. Fifty30 is a free personal project by Hemant
        Mhalsekar.
      </p>
      <h2>What Fifty30 is</h2>
      <p>
        A tool to plan and track your own spending. It works out budgets, reports and goals from what you enter. Its
        figures, tips and AI-worded text are information to help you, <strong>not financial, tax or investment
        advice</strong>. Check anything important yourself before acting on it.
      </p>
      <h2>Your account</h2>
      <ul>
        <li>One account per person, for your own use. You must be 18 or over.</li>
        <li>Keep your password to yourself. You're responsible for what happens in your account.</li>
        <li>Enter only information you are allowed to (for example, friends' names you add for splits).</li>
      </ul>
      <h2>Fair use</h2>
      <p>
        Don't try to break, overload or get around the app's limits, read other people's data, or use it for anything
        unlawful. AI features have a daily limit per person.
      </p>
      <h2>The service</h2>
      <ul>
        <li>
          Fifty30 is provided as it is, free of charge, without guarantees. It runs on free hosting: the first visit
          after a quiet spell can take a few minutes, notifications can be late, and features may change.
        </li>
        <li>
          Keep your own records of anything you can't afford to lose; you can download your expenses as CSV at any time.
        </li>
        <li>
          As far as the law allows, Fifty30 and its maker are not liable for losses from using it, from its being
          unavailable, or from decisions made with it.
        </li>
        <li>
          The service may be changed or shut down. If it shuts down, you'll be told in advance where possible, with time
          to download your data.
        </li>
        <li>An account that breaks these terms may be suspended or deleted.</li>
      </ul>
      <h2>Law</h2>
      <p>These terms are governed by the laws of India. Questions: <Mail />.</p>
    </Page>
  )
}

function DeleteAccount() {
  return (
    <Page title="Delete your account">
      <p>You can delete your Fifty30 account and all its data yourself, from the website or the app.</p>
      <ol>
        <li>Sign in.</li>
        <li>
          Open <strong>Settings</strong> (on the website, the sidebar or More; in the app, More → Settings).
        </li>
        <li>
          Choose <strong>Delete account</strong> and enter your password.
        </li>
      </ol>
      <h2>What happens</h2>
      <ul>
        <li>You're signed out everywhere at once.</li>
        <li>
          Your account and everything in it are deleted after <strong>7 days</strong>: expenses, cycles, categories,
          recurring payments, goals, friends, accounts and notification settings. Signing in during those 7 days
          cancels the deletion.
        </li>
        <li>
          Payments the app caught are kept only on your phone; uninstalling the app removes them.
        </li>
      </ul>
      <p>
        Want to keep the account but start over? <strong>Settings → Reset data</strong> deletes your budget data at once
        and keeps your sign-in.
      </p>
      <p>
        Can't sign in? Email <Mail /> from the address on the account and ask for it to be deleted.
      </p>
    </Page>
  )
}

function Contact() {
  return (
    <Page title="Contact">
      <p>
        Fifty30 is made and run by Hemant Mhalsekar. For questions, bugs, a privacy request (to see, correct or delete
        your data) or a complaint, email <Mail />.
      </p>
      <p>You'll get a reply within 7 days, and a privacy request or complaint is resolved within 30 days.</p>
      <p>
        Bugs and ideas can also go on{' '}
        <a href="https://github.com/Hemant-Mhalsekar/Fifty30-finance-tracker/issues" target="_blank" rel="noreferrer">
          GitHub
        </a>
        . Please don't post personal or financial details there.
      </p>
    </Page>
  )
}

/** One of the public pages, with links to the others and back to the app. */
export default function Legal({ path }: { path: LegalPath }) {
  return (
    <main className="legal-page">
      <nav className="legal-nav" aria-label="Legal and privacy">
        <a href="/" className="legal-home">
          Fifty30
        </a>
        {LEGAL_PAGES.map((p) => (
          <a key={p.path} href={p.path} aria-current={p.path === path ? 'page' : undefined}>
            {p.label}
          </a>
        ))}
      </nav>
      {path === '/privacy' && <Privacy />}
      {path === '/terms' && <Terms />}
      {path === '/delete-account' && <DeleteAccount />}
      {path === '/contact' && <Contact />}
    </main>
  )
}

/** The links under the login form and in Settings. */
export function LegalLinks() {
  return (
    <nav className="legal-links" aria-label="Legal and privacy">
      {LEGAL_PAGES.map((p) => (
        <a key={p.path} href={p.path}>
          {p.label}
        </a>
      ))}
    </nav>
  )
}

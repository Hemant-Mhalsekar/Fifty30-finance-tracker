import { Link } from 'react-router'
import type { Me } from '../api'
import { GearIcon, LogoutIcon, PiggyIcon, ReceiptIcon, RepeatIcon, TagIcon, UsersIcon, WalletIcon } from '../components/icons'
import { LegalLinks } from './Legal'
import { initial } from '../display'

type Props = {
  me: Me
  onLogout: () => void
  loggingOut: boolean
}

// The phone's home for everything that is not in the tab bar.
export default function More({ me, onLogout, loggingOut }: Props) {
  return (
    <section className="narrow sections">
      <div className="page-head">
        <h1>More</h1>
      </div>
      <div className="card profile-card">
        <span className="avatar" aria-hidden="true">
          {initial(me.name, me.email)}
        </span>
        <div className="who">
          <p className="expense-description">{me.name ?? 'Signed in as'}</p>
          <p className="muted">{me.email}</p>
        </div>
      </div>
      <div className="card">
        <ul className="menu-list">
          <li>
            <Link to="/budgets">
              <span className="badge-icon">
                <WalletIcon />
              </span>
              Budgets
            </Link>
          </li>
          <li>
            <Link to="/goals">
              <span className="badge-icon">
                <PiggyIcon />
              </span>
              Saving goals
            </Link>
          </li>
          <li>
            <Link to="/recurring">
              <span className="badge-icon">
                <RepeatIcon />
              </span>
              Recurring expenses
            </Link>
          </li>
          <li>
            <Link to="/subscriptions">
              <span className="badge-icon">
                <RepeatIcon />
              </span>
              Subscriptions
            </Link>
          </li>
          <li>
            <Link to="/net-worth">
              <span className="badge-icon">
                <WalletIcon />
              </span>
              Net worth
            </Link>
          </li>
          <li>
            <Link to="/friends">
              <span className="badge-icon">
                <UsersIcon />
              </span>
              Friends and splits
            </Link>
          </li>
          <li>
            <Link to="/import">
              <span className="badge-icon">
                <ReceiptIcon />
              </span>
              Import a statement
            </Link>
          </li>
          <li>
            <Link to="/categories">
              <span className="badge-icon">
                <TagIcon />
              </span>
              Categories
            </Link>
          </li>
          <li>
            <Link to="/settings">
              <span className="badge-icon">
                <GearIcon />
              </span>
              Settings
            </Link>
          </li>
        </ul>
      </div>
      <div className="card">
        <ul className="menu-list">
          <li>
            <button type="button" className="logout" onClick={onLogout} disabled={loggingOut}>
              <span className="badge-icon">
                <LogoutIcon />
              </span>
              Log out
            </button>
          </li>
        </ul>
      </div>
      <LegalLinks />
    </section>
  )
}

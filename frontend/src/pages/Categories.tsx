import { useEffect, useId, useState, type CSSProperties, type FormEvent } from 'react'
import { createCategory, deleteCategory, listCategories, updateCategory, type BudgetType, type Category } from '../api'
import EmojiPicker from '../components/EmojiPicker'
import LimitField from '../components/LimitField'
import { formatPaiseShort } from '../money'
import { CategoryIcon } from '../components/icons'
import { typeClass } from '../display'
import { TYPE_COLORS, TYPE_LABELS } from '../labels'
import PageSkeleton from '../components/PageSkeleton'

const MAX_NAME_LENGTH = 50
const TYPES = Object.keys(TYPE_LABELS) as BudgetType[]
const GROUP_TITLES: Record<BudgetType, string> = {
  NEED: 'Needs',
  WANT: 'Wants',
  INVESTMENT: 'Investments',
}

const byName = (a: Category, b: Category) => a.name.localeCompare(b.name)

export default function Categories() {
  const [categories, setCategories] = useState<Category[] | null>(null)
  const [loadError, setLoadError] = useState<string | null>(null)

  useEffect(() => {
    let cancelled = false
    listCategories(true)
      .then((all) => {
        if (!cancelled) setCategories(all)
      })
      .catch((e: unknown) => {
        if (!cancelled) setLoadError(e instanceof Error ? e.message : 'Something went wrong')
      })
    return () => {
      cancelled = true
    }
  }, [])

  function replace(updated: Category) {
    setCategories((all) => all?.map((c) => (c.id === updated.id ? updated : c)) ?? null)
  }

  function remove(id: string) {
    setCategories((all) => all?.filter((c) => c.id !== id) ?? null)
  }

  if (!categories) {
    return (
      <section className="narrow">
        <h1>Categories</h1>
        {loadError ? (
          <p className="error" role="alert">
            {loadError}
          </p>
        ) : (
          <PageSkeleton variant="list" />
        )}
      </section>
    )
  }

  const active = categories.filter((c) => !c.archived)
  const archived = categories.filter((c) => c.archived).sort(byName)
  const protectedOnes = active.filter((c) => c.type === null).sort(byName)

  return (
    <section className="categories sections">
      <div className="page-head">
        <div>
          <h1>Categories</h1>
          <p className="sub">
            Changing a category&apos;s type affects new expenses only. Expenses already logged keep the type they had.
          </p>
        </div>
      </div>

      <AddCategoryForm onAdded={(c) => setCategories((all) => [...(all ?? []), c])} />

      <div className="category-grid">
        {TYPES.map((type) => {
          const group = active.filter((c) => c.type === type).sort(byName)
          return (
            <article key={type} className="card">
              <h2 className="category-name">
                <span className="dot" style={{ '--c': TYPE_COLORS[type] } as CSSProperties} aria-hidden="true" />
                {GROUP_TITLES[type]}
              </h2>
              {group.length === 0 ? (
                <p className="muted">None</p>
              ) : (
                <ul className="category-list">
                  {group.map((c) => (
                    <CategoryRow key={c.id} category={c} onChanged={replace} onDeleted={remove} />
                  ))}
                </ul>
              )}
            </article>
          )
        })}

        {protectedOnes.length > 0 && (
          <article className="card">
            <h2>Pick the type each time</h2>
            <ul className="category-list">
              {protectedOnes.map((c) => (
                <li key={c.id} className="category-row">
                  <div className="category-summary">
                    <span className="category-name">
                      <span className="badge-icon small">
                        <CategoryIcon name={c.name} type={null} emoji={c.emoji} size={18} />
                      </span>
                      {c.name}
                    </span>
                    <span className="muted">Built in</span>
                  </div>
                  <p className="hint">You choose need, want or investment for each expense.</p>
                  <EmojiPicker
                    value={c.emoji ?? null}
                    label={`Emoji for ${c.name}`}
                    onChange={(e) => {
                      void updateCategory(c.id, { emoji: e ?? '' }).then(replace, () => {})
                    }}
                  />
                  <LimitField
                    limitPaise={c.limitPaise}
                    onSave={async (paise) => replace(await updateCategory(c.id, { limitPaise: paise }))}
                  />
                </li>
              ))}
            </ul>
          </article>
        )}

        {archived.length > 0 && (
          <article className="card">
            <h2>Archived</h2>
            <p className="muted">Hidden when adding expenses. Past expenses still count in reports.</p>
            <ul className="category-list">
              {archived.map((c) => (
                <CategoryRow key={c.id} category={c} onChanged={replace} onDeleted={remove} />
              ))}
            </ul>
          </article>
        )}
      </div>
    </section>
  )
}

function AddCategoryForm({ onAdded }: { onAdded: (category: Category) => void }) {
  const [name, setName] = useState('')
  const [type, setType] = useState<BudgetType>('WANT')
  const [error, setError] = useState<string | null>(null)
  const [submitting, setSubmitting] = useState(false)
  const [emoji, setEmoji] = useState<string | null>(null)

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (submitting) return
    const trimmed = name.trim()
    if (trimmed === '') {
      setError('Enter a name')
      return
    }
    setSubmitting(true)
    setError(null)
    try {
      onAdded(await createCategory(trimmed, type, emoji))
      setName('')
      setEmoji(null)
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setSubmitting(false)
    }
  }

  return (
    <form className="card inline-form" onSubmit={handleSubmit} noValidate>
      <h2>New category</h2>
      <EmojiPicker value={emoji} onChange={setEmoji} />
      <div className="inline-fields">
        <input
          aria-label="Category name"
          type="text"
          placeholder="Name"
          maxLength={MAX_NAME_LENGTH}
          value={name}
          onChange={(e) => setName(e.target.value)}
        />
        <select aria-label="Category type" value={type} onChange={(e) => setType(e.target.value as BudgetType)}>
          {TYPES.map((t) => (
            <option key={t} value={t}>
              {TYPE_LABELS[t]}
            </option>
          ))}
        </select>
        <button type="submit" disabled={submitting}>
          Add
        </button>
      </div>
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
    </form>
  )
}

type RowProps = {
  category: Category
  onChanged: (category: Category) => void
  onDeleted: (id: string) => void
}

// Collapsed: name, type and one Edit button, so a long list stays calm on a phone.
// Expanded: rename, retype, archive and delete, each a full-size control.
function CategoryRow({ category, onChanged, onDeleted }: RowProps) {
  const [open, setOpen] = useState(false)
  const [name, setName] = useState(category.name)
  const [confirmDelete, setConfirmDelete] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const panelId = useId()

  async function run(action: () => Promise<void>) {
    setBusy(true)
    setError(null)
    try {
      await action()
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setBusy(false)
    }
  }

  function saveName(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const trimmed = name.trim()
    if (trimmed === '') {
      setError('Enter a name')
      return
    }
    if (trimmed === category.name) return
    run(async () => onChanged(await updateCategory(category.id, { name: trimmed })))
  }

  function close() {
    setOpen(false)
    setConfirmDelete(false)
    setError(null)
    setName(category.name)
  }

  return (
    <li className="category-row">
      <div className="category-summary">
        <span className="category-name">
          <span className={`badge-icon small ${typeClass(category.type)}`}>
            <CategoryIcon name={category.name} type={category.type} emoji={category.emoji} size={18} />
          </span>
          {category.name}
          {category.limitPaise ? (
            <span className="muted limit-note">limit {formatPaiseShort(category.limitPaise)}</span>
          ) : null}
        </span>
        <button
          type="button"
          className="ghost"
          aria-expanded={open}
          aria-controls={panelId}
          aria-label={`${open ? 'Close' : 'Edit'} ${category.name}`}
          onClick={() => (open ? close() : setOpen(true))}
        >
          {open ? 'Done' : 'Edit'}
        </button>
      </div>

      {open && (
        <div className="category-panel" id={panelId}>
          <form className="field" onSubmit={saveName} noValidate>
            <label htmlFor={`${panelId}-name`}>Name</label>
            <div className="inline-fields">
              <input
                id={`${panelId}-name`}
                type="text"
                maxLength={MAX_NAME_LENGTH}
                value={name}
                onChange={(e) => setName(e.target.value)}
              />
              <button type="submit" className="secondary" disabled={busy || name.trim() === category.name}>
                Rename
              </button>
            </div>
          </form>

          <div className="field">
            <span className="label-text">Emoji</span>
            <EmojiPicker
              value={category.emoji ?? null}
              disabled={busy}
              onChange={(e) => run(async () => onChanged(await updateCategory(category.id, { emoji: e ?? '' })))}
            />
          </div>

          <LimitField
            limitPaise={category.limitPaise}
            disabled={busy}
            onSave={(paise) => run(async () => onChanged(await updateCategory(category.id, { limitPaise: paise })))}
          />

          <div className="field">
            <label htmlFor={`${panelId}-type`}>Type</label>
            <select
              id={`${panelId}-type`}
              value={category.type ?? ''}
              disabled={busy}
              onChange={(e) =>
                run(async () => onChanged(await updateCategory(category.id, { type: e.target.value as BudgetType })))
              }
            >
              {TYPES.map((t) => (
                <option key={t} value={t}>
                  {TYPE_LABELS[t]}
                </option>
              ))}
            </select>
            <p className="hint">Affects new expenses only.</p>
          </div>

          <div className="row-actions">
            <button
              type="button"
              className="secondary"
              disabled={busy}
              onClick={() =>
                run(async () => onChanged(await updateCategory(category.id, { archived: !category.archived })))
              }
            >
              {category.archived ? 'Restore' : 'Archive'}
            </button>
            {confirmDelete ? (
              <>
                <button
                  type="button"
                  className="danger"
                  disabled={busy}
                  onClick={() =>
                    // On failure (usually: it still has expenses) the confirm stays open with the archive hint.
                    run(async () => {
                      await deleteCategory(category.id)
                      onDeleted(category.id)
                    })
                  }
                >
                  Confirm delete
                </button>
                <button type="button" className="secondary" disabled={busy} onClick={() => setConfirmDelete(false)}>
                  Keep
                </button>
              </>
            ) : (
              <button type="button" className="danger-outline" disabled={busy} onClick={() => setConfirmDelete(true)}>
                Delete
              </button>
            )}
          </div>

          {error && (
            <p className="error row-error" role="alert">
              {error}
              {confirmDelete && ' Archive it instead to hide it from new expenses.'}
            </p>
          )}
        </div>
      )}
    </li>
  )
}

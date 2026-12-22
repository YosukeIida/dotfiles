import type { Register } from 'claude-code'

const FAMILIES: Record<string, string> = { opus: 'Opus', sonnet: 'Sonnet', haiku: 'Haiku', fable: 'Fable' }

const modelLabel = (model: string) => {
  const [family = '', ...version] = model.replace(/^.*?claude-/, '').split('-')
  const name = FAMILIES[family]
  if (!name) return model
  return [name, version.filter(v => !/^\d{8}$/.test(v)).join('.')].filter(Boolean).join(' ')
}

export const register: Register = on => {
  on('ui.render', { component: 'AgentRow' }, ($, e, next) => {
    const { name = 'agent', model, tokenCount, contextWindowSize } = e.props
    if (!model) return next(e)
    const context = contextWindowSize
      ? `\x1b[38;5;245m ctx ${Math.floor((tokenCount * 100) / contextWindowSize)}%\x1b[0m`
      : ''
    const body = `\x1b[1m${name}\x1b[0m \x1b[38;5;183m[${modelLabel(model)}]\x1b[0m${context}`
    return next({ ...e, props: { ...e.props, body } })
  })
}

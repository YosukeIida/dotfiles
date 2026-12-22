import { expect, test } from 'claude-code/testing'

const AGENT = {
  id: 'a1',
  description: 'look around',
  type: 'Explore',
  status: 'running',
  kind: 'local_agent',
  taskStatus: 'running',
  label: 'look around',
  startTime: 0,
  cwd: '/',
  tokenSamples: [],
  hasRow: true,
  rowIds: ['a1'],
  isHidden: false,
} as const

const row = (name: string, model: string, context: string) =>
  `\x1b[1m${name}\x1b[0m \x1b[38;5;183m[${model}]\x1b[0m${context && `\x1b[38;5;245m ${context}\x1b[0m`}`

const CASES = [
  [{ name: 'scout', model: 'claude-opus-5-6', tokenCount: 25_999, contextWindowSize: 200_000 }, row('scout', 'Opus 5.6', 'ctx 12%')],
  [{ model: 'claude-haiku-4-5-20251001', tokenCount: 0, contextWindowSize: 200_000 }, row('agent', 'Haiku 4.5', 'ctx 0%')],
  [{ name: 'scout', model: 'gpt-6.2', tokenCount: 10 }, row('scout', 'gpt-6.2', '')],
  [{ name: 'scout', tokenCount: 10 }, undefined],
] as const

test('the row shows the model and the share of its context window', async ($, on) => {
  const bodies: (string | undefined)[] = []
  on('ui.render', { component: 'AgentRow' }, ($, e) => {
    bodies.push(e.props.body)
    const { Text } = $.ui.resolve(e)
    return h(Text, null, 'engine')
  })

  for (const [props] of CASES) {
    const ui = await $.ui.mount({
      plugin: 'agent-row-model',
      surface: 'terminal',
      component: 'AgentRow',
      requestId: 'a1',
      props: { ...AGENT, ...props },
    })
    await ui.unmount()
  }

  expect(bodies).toEqual(CASES.map(([, body]) => body))
})

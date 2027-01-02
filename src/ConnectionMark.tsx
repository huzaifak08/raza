import { mdiSignalCellular1, mdiSignalCellular2, mdiSignalCellular3 } from '@mdi/js'
import type { Participant } from 'livekit-client'
import { connectionOf } from './connection.ts'
import { Icon } from './IconButton.tsx'

const SIGNAL = { weak: mdiSignalCellular1, normal: mdiSignalCellular2, strong: mdiSignalCellular3 }

export default function ConnectionMark({ participant }: { participant: Participant }) {
  const connection = connectionOf(participant)
  if (!connection) return null
  const { strength, speed } = connection
  const text = `${strength[0].toUpperCase()}${strength.slice(1)} connection${speed ? `, ${speed} download` : ''}`
  return (
    <span className={`connection ${strength}`} role="img" aria-label={text} title={text}>
      <Icon path={SIGNAL[strength]} />
      {speed}
    </span>
  )
}

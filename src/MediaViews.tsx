import { useEffect, useRef } from 'react'
import type { Track } from 'livekit-client'

export function VideoView(props: {
  track: Track
  className?: string
  onSize?: (width: number, height: number) => void
}) {
  const { track, onSize } = props
  const ref = useRef<HTMLVideoElement>(null)
  useEffect(() => {
    const element = ref.current!
    track.attach(element)
    return () => void track.detach(element)
  }, [track])
  return (
    <video
      ref={ref}
      className={props.className}
      autoPlay
      playsInline
      muted
      onResize={({ currentTarget: v }) => onSize?.(v.videoWidth, v.videoHeight)}
    />
  )
}

export function AudioView({ track }: { track: Track }) {
  const ref = useRef<HTMLAudioElement>(null)
  useEffect(() => {
    const element = ref.current!
    track.attach(element)
    return () => void track.detach(element)
  }, [track])
  return <audio ref={ref} autoPlay />
}

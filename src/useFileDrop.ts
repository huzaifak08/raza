import { useEffect, useRef, useState } from 'react'

const hasFiles = (event: DragEvent) => !!event.dataTransfer?.types.includes('Files')

/** Files can be dropped anywhere. Without this, the browser would open them and end the call. */
export function useFileDrop(onDrop: (files: FileList) => void) {
  const [over, setOver] = useState(false)
  const latest = useRef(onDrop)
  useEffect(() => {
    latest.current = onDrop
  })
  useEffect(() => {
    let timer: ReturnType<typeof setTimeout>
    const onOver = (event: DragEvent) => {
      if (!hasFiles(event)) return
      event.preventDefault()
      setOver(true)
      // Comes again and again while something is over the page, and there is no sure sign of its end.
      clearTimeout(timer)
      timer = setTimeout(() => setOver(false), 500)
    }
    const onFiles = (event: DragEvent) => {
      if (!hasFiles(event)) return
      event.preventDefault()
      clearTimeout(timer)
      setOver(false)
      latest.current(event.dataTransfer!.files)
    }
    window.addEventListener('dragover', onOver)
    window.addEventListener('drop', onFiles)
    return () => {
      clearTimeout(timer)
      window.removeEventListener('dragover', onOver)
      window.removeEventListener('drop', onFiles)
    }
  }, [])
  return over
}

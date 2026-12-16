import { useState, type ChangeEvent } from 'react'
import { useTranslation } from 'react-i18next'
import { useNavigate } from 'react-router-dom'
import { useUploadPrescription } from '../../api/pharmacy-hooks'
import { errorMessage } from '../../lib/errors'
import { shrinkPhoto } from '../../lib/photo'

export const PHOTO_TYPES = ['image/jpeg', 'image/png', 'image/webp']
const MAX_BYTES = 10 * 1024 * 1024

/** Sends a prescription photo, then opens the page where the patient checks what was read. */
export function useSendPrescription() {
  const { t } = useTranslation()
  const navigate = useNavigate()
  const upload = useUploadPrescription()
  const [problem, setProblem] = useState<string | null>(null)

  async function onFile(event: ChangeEvent<HTMLInputElement>) {
    const file = event.target.files?.[0]
    event.target.value = ''
    if (!file) return
    if (!PHOTO_TYPES.includes(file.type)) return setProblem(t('credentials.wrongType'))
    setProblem(null)
    try {
      const photo = await shrinkPhoto(file)
      if (photo.size > MAX_BYTES) return setProblem(t('credentials.tooLarge'))
      const read = await upload.mutateAsync(photo)
      navigate(`/medicines/prescriptions/${read.id}`)
    } catch (error) {
      setProblem(errorMessage(error, t))
    }
  }

  return { onFile, problem, reading: upload.isPending }
}

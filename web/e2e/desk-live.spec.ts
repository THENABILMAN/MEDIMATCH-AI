import { expect, test } from '@playwright/test'
import { setup } from './support/mock-backend'

/** Makes the page believe its window is behind another one, as the browser does. */
async function hide(page: import('@playwright/test').Page, hidden: boolean) {
  await page.evaluate((value) => {
    Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => (value ? 'hidden' : 'visible') })
    Object.defineProperty(document, 'hidden', { configurable: true, get: () => value })
    document.dispatchEvent(new Event('visibilitychange'))
  }, hidden)
}

test('a new message shows without a refresh, even in a window behind another', async ({ page }) => {
  const backend = await setup(page, { role: 'assistant' })
  await page.goto('/assistant/messages')
  await expect(page.getByText('Is the doctor in today?').last()).toBeVisible()
  await hide(page, true)
  backend.deskMessages.push({ id: 'm9', thread_id: 't1', sender_role: 'patient', sender_name: 'Karim', body: 'I am outside now', created_at: new Date().toISOString() })
  await expect(page.getByText('I am outside now')).toBeAttached({ timeout: 8000 })
  await hide(page, false)
  await expect(page.getByText('I am outside now')).toBeVisible()
})

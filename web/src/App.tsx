import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { lazy, Suspense, type ComponentType, type LazyExoticComponent } from 'react'
import { BrowserRouter, Route, Routes } from 'react-router-dom'
import { ApiError } from './api/client'
import { NeedsDoctorProfile } from './components/common/NeedsDoctorProfile'
import { ProtectedRoute } from './components/common/ProtectedRoute'
import { AppShell } from './components/layout/app-shell'
import { Skeleton } from './components/ui/skeleton'
import { ToastProvider } from './components/ui/toast'
import { TooltipProvider } from './components/ui/tooltip'
import { AuthProvider } from './contexts/AuthContext'
import type { UserRole } from './types'

const HomePage = lazy(() => import('./pages/HomePage'))
const NotFoundPage = lazy(() => import('./pages/NotFoundPage'))
const LegalPage = lazy(() => import('./pages/LegalPage'))
const ForDoctorsPage = lazy(() => import('./pages/ForDoctorsPage'))
const LoginPage = lazy(() => import('./pages/auth/LoginPage'))
const RegisterPage = lazy(() => import('./pages/auth/RegisterPage'))
const ChatPage = lazy(() => import('./pages/patient/ChatPage'))
const DoctorSearchPage = lazy(() => import('./pages/patient/DoctorSearchPage'))
const DoctorDetailPage = lazy(() => import('./pages/patient/DoctorDetailPage'))
const MyAppointmentsPage = lazy(() => import('./pages/patient/MyAppointmentsPage'))
const PayDepositPage = lazy(() => import('./pages/patient/PayDepositPage'))
const AccountPage = lazy(() => import('./pages/patient/AccountPage'))
const MyRecordsPage = lazy(() => import('./pages/patient/MyRecordsPage'))
const RecordPage = lazy(() => import('./pages/patient/RecordPage'))
const MessagesPage = lazy(() => import('./pages/patient/MessagesPage'))
const MedicinesPage = lazy(() => import('./pages/patient/MedicinesPage'))
const PrescriptionPage = lazy(() => import('./pages/patient/PrescriptionPage'))
const CartPage = lazy(() => import('./pages/patient/CartPage'))
const CheckoutPage = lazy(() => import('./pages/patient/CheckoutPage'))
const OrderPage = lazy(() => import('./pages/patient/OrderPage'))
const PharmacyOrdersPage = lazy(() => import('./pages/pharmacy/PharmacyOrdersPage'))
const PharmacyOrderPage = lazy(() => import('./pages/pharmacy/PharmacyOrderPage'))
const PharmacyMedicinesPage = lazy(() => import('./pages/pharmacy/PharmacyMedicinesPage'))
const PharmacySettingsPage = lazy(() => import('./pages/pharmacy/PharmacySettingsPage'))
const AdminPharmaciesPage = lazy(() => import('./pages/admin/AdminPharmaciesPage'))
const AssistantsPage = lazy(() => import('./pages/doctor/AssistantsPage'))
const TodayPage = lazy(() => import('./pages/assistant/TodayPage'))
const DaysPage = lazy(() => import('./pages/assistant/DaysPage'))
const InboxPage = lazy(() => import('./pages/assistant/InboxPage'))
const OnboardingPage = lazy(() => import('./pages/doctor/OnboardingPage'))
const DoctorProfilePage = lazy(() => import('./pages/doctor/DoctorProfilePage'))
const CredentialsPage = lazy(() => import('./pages/doctor/CredentialsPage'))
const VerificationPage = lazy(() => import('./pages/doctor/VerificationPage'))
const DoctorBillingPage = lazy(() => import('./pages/doctor/DoctorBillingPage'))
const AvailabilityPage = lazy(() => import('./pages/doctor/AvailabilityPage'))
const DoctorAppointmentsPage = lazy(() => import('./pages/doctor/DoctorAppointmentsPage'))
const PatientsPage = lazy(() => import('./pages/doctor/PatientsPage'))
const PatientDetailPage = lazy(() => import('./pages/doctor/PatientDetailPage'))
const RecordEditorPage = lazy(() => import('./pages/doctor/RecordEditorPage'))
const AdminQueuePage = lazy(() => import('./pages/admin/AdminQueuePage'))
const AdminDoctorsPage = lazy(() => import('./pages/admin/AdminDoctorsPage'))
const AdminPatientsPage = lazy(() => import('./pages/admin/AdminPatientsPage'))
const AdminBillingPage = lazy(() => import('./pages/admin/AdminBillingPage'))
const AdminPaymentsPage = lazy(() => import('./pages/admin/AdminPaymentsPage'))
const AdminSpecialtiesPage = lazy(() => import('./pages/admin/AdminSpecialtiesPage'))
const AdminAuditLogsPage = lazy(() => import('./pages/admin/AdminAuditLogsPage'))
// Referencing import.meta.env.DEV here removes the page from production bundles
const ComponentsPage = import.meta.env.DEV ? lazy(() => import('./pages/dev/ComponentsPage')) : null

const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      staleTime: 1000 * 60 * 2,
      refetchOnWindowFocus: false,
      retry: (failures, error) => !(error instanceof ApiError && error.status < 500) && failures < 1,
    },
  },
})

function PageFallback() {
  return (
    <div className="page-gutter py-8">
      <Skeleton className="h-10 w-64" />
      <Skeleton className="mt-4 h-40" />
    </div>
  )
}

function guarded(Page: LazyExoticComponent<ComponentType>, roles: UserRole[]) {
  return (
    <ProtectedRoute allowedRoles={roles}>
      {roles.length === 1 && roles[0] === 'doctor' ? (
        <NeedsDoctorProfile>
          <Page />
        </NeedsDoctorProfile>
      ) : (
        <Page />
      )}
    </ProtectedRoute>
  )
}

export function App() {
  return (
    <QueryClientProvider client={queryClient}>
      <ToastProvider>
        <TooltipProvider delayDuration={300}>
          <AuthProvider>
            <BrowserRouter>
              <Suspense fallback={<PageFallback />}>
                <Routes>
                  <Route element={<AppShell />}>
                    <Route path="/" element={<HomePage />} />
                    <Route path="/login" element={<LoginPage />} />
                    <Route path="/register" element={<RegisterPage />} />
                    <Route path="/doctors" element={<DoctorSearchPage />} />
                    <Route path="/doctors/:id" element={<DoctorDetailPage />} />
                    <Route path="/for-doctors" element={<ForDoctorsPage />} />
                    <Route path="/privacy" element={<LegalPage page="privacy" />} />
                    <Route path="/terms" element={<LegalPage page="terms" />} />

                    <Route path="/chat/:conversationId?" element={guarded(ChatPage, ['patient', 'admin'])} />
                    <Route path="/appointments" element={guarded(MyAppointmentsPage, ['patient', 'admin'])} />
                    <Route path="/appointments/:id/pay" element={guarded(PayDepositPage, ['patient'])} />
                    <Route path="/records" element={guarded(MyRecordsPage, ['patient'])} />
                    <Route path="/records/:id" element={guarded(RecordPage, ['patient'])} />
                    <Route path="/messages/:threadId?" element={guarded(MessagesPage, ['patient'])} />
                    <Route path="/account" element={guarded(AccountPage, ['patient', 'doctor', 'assistant', 'pharmacy', 'admin'])} />

                    <Route path="/medicines" element={guarded(MedicinesPage, ['patient'])} />
                    <Route path="/medicines/prescriptions/:prescriptionId" element={guarded(PrescriptionPage, ['patient'])} />
                    <Route path="/medicines/records/:recordId" element={guarded(PrescriptionPage, ['patient'])} />
                    <Route path="/medicines/cart" element={guarded(CartPage, ['patient'])} />
                    <Route path="/medicines/checkout" element={guarded(CheckoutPage, ['patient'])} />
                    <Route path="/medicines/orders/:id" element={guarded(OrderPage, ['patient'])} />

                    <Route path="/pharmacy" element={guarded(PharmacyOrdersPage, ['pharmacy'])} />
                    <Route path="/pharmacy/orders/:id" element={guarded(PharmacyOrderPage, ['pharmacy'])} />
                    <Route path="/pharmacy/medicines" element={guarded(PharmacyMedicinesPage, ['pharmacy'])} />
                    <Route path="/pharmacy/settings" element={guarded(PharmacySettingsPage, ['pharmacy'])} />

                    <Route path="/assistant" element={guarded(TodayPage, ['assistant'])} />
                    <Route path="/assistant/days" element={guarded(DaysPage, ['assistant'])} />
                    <Route path="/assistant/messages" element={guarded(InboxPage, ['assistant'])} />

                    <Route path="/doctor/onboarding" element={guarded(OnboardingPage, ['doctor'])} />
                    <Route path="/doctor/profile" element={guarded(DoctorProfilePage, ['doctor'])} />
                    <Route path="/doctor/credentials" element={guarded(CredentialsPage, ['doctor'])} />
                    <Route path="/doctor/verification" element={guarded(VerificationPage, ['doctor'])} />
                    <Route path="/doctor/availability" element={guarded(AvailabilityPage, ['doctor'])} />
                    <Route path="/doctor/billing" element={guarded(DoctorBillingPage, ['doctor'])} />
                    <Route path="/doctor/assistants" element={guarded(AssistantsPage, ['doctor'])} />
                    <Route path="/doctor/messages" element={guarded(InboxPage, ['doctor'])} />
                    <Route path="/doctor/appointments" element={guarded(DoctorAppointmentsPage, ['doctor'])} />
                    <Route path="/doctor/patients" element={guarded(PatientsPage, ['doctor'])} />
                    <Route path="/doctor/patients/:id" element={guarded(PatientDetailPage, ['doctor'])} />
                    <Route path="/doctor/records/new" element={guarded(RecordEditorPage, ['doctor'])} />
                    <Route path="/doctor/records/:id" element={guarded(RecordEditorPage, ['doctor'])} />

                    <Route path="/admin/queue" element={guarded(AdminQueuePage, ['admin'])} />
                    <Route path="/admin/doctors" element={guarded(AdminDoctorsPage, ['admin'])} />
                    <Route path="/admin/patients" element={guarded(AdminPatientsPage, ['admin'])} />
                    <Route path="/admin/billing" element={guarded(AdminBillingPage, ['admin'])} />
                    <Route path="/admin/payments" element={guarded(AdminPaymentsPage, ['admin'])} />
                    <Route path="/admin/pharmacies" element={guarded(AdminPharmaciesPage, ['admin'])} />
                    <Route path="/admin/specialties" element={guarded(AdminSpecialtiesPage, ['admin'])} />
                    <Route path="/admin/audit-logs" element={guarded(AdminAuditLogsPage, ['admin'])} />

                    {ComponentsPage && <Route path="/dev/components" element={<ComponentsPage />} />}
                    <Route path="*" element={<NotFoundPage />} />
                  </Route>
                </Routes>
              </Suspense>
            </BrowserRouter>
          </AuthProvider>
        </TooltipProvider>
      </ToastProvider>
    </QueryClientProvider>
  )
}

export default App

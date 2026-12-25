/// Keep titles tied to the active URL, including Back/Forward and role tabs.
String pageTitleForPath(String path) {
  final title = switch (path) {
    '/admin/verify-qr' || '/registrar/verify-qr' => 'Verify QR',
    '/' => 'Home',
    '/student/request' => 'Request clearance',
    '/student/resubmit' => 'Resubmit request',
    '/student/status' => 'Check status',
    '/auth/login' => 'Staff login',
    '/auth/forgot-password' => 'Forgot password',
    '/auth/reset-password' => 'Set new password',
    '/auth/change-password' => 'Change password',
    '/auth/check' => 'Restoring session',
    '/auth/blocked' => 'Account access',
    '/profile' => 'Profile',
    '/notifications' => 'Notifications',
    '/admin' => 'Staff accounts',
    '/admin/create' => 'Create staff account',
    '/admin/reassign' => 'Setup',
    '/admin/reassign/delegations' => 'Delegations',
    '/admin/reassign/hold_types' => 'Hold types',
    '/admin/reassign/domains' => 'Allowed email domains',
    '/admin/reassign/settings' => 'Settings',
    '/admin/reassign/positions' => 'Positions',
    '/admin/reassign/document_types' => 'Document types',
    '/admin/reassign/clearance_purposes' => 'Purposes',
    '/admin/reassign/consent' => 'Terms and privacy text',
    '/registrar' => 'Verify requests',
    '/registrar/final' => 'Final confirmation',
    '/staff' => 'Pending requests',
    '/staff/history' => 'History',
    '/analytics' || '/admin/analytics' || '/registrar/analytics' => 'Analytics',
    '/requests' || '/admin/requests' || '/registrar/requests' => 'Requests',
    '/admin/request-detail' || '/registrar/request-detail' => 'Request details',
    _ when RegExp(r'^/staff/request/[^/]+$').hasMatch(path) =>
      'Request details',
    _ when RegExp(r'^/registrar/reject/[^/]+$').hasMatch(path) =>
      'Reject request',
    _ => 'Page not found',
  };
  return '$title | EVSU Clearance';
}

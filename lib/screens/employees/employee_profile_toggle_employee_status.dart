part of 'employees_screen.dart';

Future<void> toggleEmployeeStatus(BuildContext context, Map emp, bool active) async {
  final ok = await confirm(
    context,
    active ? 'Activate employee?' : 'Make employee inactive?',
    message: active
        ? 'Activate ${emp['name']}? They can sign in again with their existing account.'
        : 'Make ${emp['name']} inactive?\n\nThis employee will no longer be able to log in, but all Employee data, Wallet history and assigned Roles will be preserved.',
    ok: active ? 'Activate' : 'Make Inactive',
    danger: !active,
  );
  if (!ok) return;
  try {
    await callServer(_fnEmp, 'setEmployeeStatus', {'employee_id': emp['id'], 'active': active});
    toast(active ? 'Employee activated' : 'Employee made inactive');
  } catch (e) {
    toastError(e);
  }
}

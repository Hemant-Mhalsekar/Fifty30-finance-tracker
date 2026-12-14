/// An answer the app could not use. status 0 means the request never reached the server.
class ApiException implements Exception {
  const ApiException(this.status, this.message);

  final int status;
  final String message;

  bool get isNetwork => status == 0;

  @override
  String toString() => message;
}

const noConnectionMessage = 'No connection. Check your internet and try again.';
const serverUnreachableMessage = 'The server is restarting or unreachable. Please try again in a minute.';
const sessionEndedMessage = 'Your session ended. Please log in again.';

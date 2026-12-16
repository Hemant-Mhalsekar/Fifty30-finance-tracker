/// An answer the app could not use. status 0 means the request never reached the server.
class ApiException implements Exception {
  const ApiException(this.status, this.message, {this.timedOut = false});

  final int status;
  final String message;

  /// No answer in time. Unlike a refused connection, this is what a sleeping server looks like.
  final bool timedOut;

  bool get isNetwork => status == 0;

  @override
  String toString() => message;
}

const noConnectionMessage = 'No connection. Check your internet and try again.';
const serverUnreachableMessage = 'The server is restarting or unreachable. Please try again in a minute.';
const sessionEndedMessage = 'Your session ended. Please log in again.';

import 'package:fifty30/core/heard.dart';
import 'package:flutter_test/flutter_test.dart';

// "I paid 250 for groceries" is often heard as "I paid 254 groceries".
void main() {
  test('spots an amount that may have swallowed a "for" or "to"', () {
    expect(maySwallowForOrTo('I paid 254 groceries'), isTrue);
    expect(maySwallowForOrTo('sent 5002 Rahul'), isTrue);
    expect(maySwallowForOrTo('I paid 250 for groceries'), isFalse);
    expect(maySwallowForOrTo('groceries 254'), isFalse);
    expect(maySwallowForOrTo('254 rupees for groceries'), isFalse);
    expect(maySwallowForOrTo('chai 4 cups'), isFalse);
    expect(maySwallowForOrTo('uber 230 yesterday'), isFalse);
  });

  test('prefers a guess that kept the "for"', () {
    expect(pickHeard(['I paid 254 groceries', 'I paid 250 for groceries']), 'I paid 250 for groceries');
  });

  test('keeps the first guess when it is fine, or no other guess is better', () {
    expect(pickHeard(['chai 40', 'try 40']), 'chai 40');
    expect(pickHeard(['I paid 254 groceries', 'I paid to groceries']), 'I paid 254 groceries');
    expect(pickHeard([]), '');
  });
}

# How does a chatbot choose its next word?

Checked 2026-12-25 against:
- https://machinelearningmastery.com/how-llms-choose-their-words-a-practical-walk-through-of-logits-softmax-and-sampling/

## Claims used
- Ask a chatbot a question, and it seems to have the whole answer ready.
- But it writes one small piece at a time, usually a word or part of a word.
- Say it has written, the cat sat on the.
- It looks at the words so far, and gives every word it knows a chance of coming next.
- Mat gets a big chance.
- Banana gets almost none.
- From practice.
- It was shown a huge amount of writing, and had to guess each next word.
- Every wrong guess changed its settings a tiny bit.
- After billions of guesses, it got very good.
- Not always.
- It's like spinning a wheel where likely words get bigger slices.
- It adds the word it lands on, and starts again.
- That's why the same question can get different answers.
- Go deeper: A likely word isn't always a true one. That's how a chatbot can sound completely sure and still be wrong.

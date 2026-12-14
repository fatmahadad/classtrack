export function autoGradeQuiz(questions: unknown[], answers: unknown[]): number {
  return questions.reduce<number>((score, value, index) => {
    if (!value || typeof value !== "object") return score;
    const question = value as Record<string, unknown>;
    const answer = answers[index];
    const type = question.type ?? "multipleChoice";
    const correct = type === "trueFalse"
      ? String(answer) === String(question.correctAnswer)
      : type === "definition"
        ? typeof answer === "string" && typeof question.correctAnswer === "string" &&
          isDefinitionAnswerClose(answer, question.correctAnswer)
        : question.correctIndex === answer;
    return score + (correct ? 1 : 0);
  }, 0);
}

/**
 * Deterministic written-answer check: ignores punctuation/common connector
 * words, accepts close spelling, and supports equivalent answer phrases split
 * with |, ;, or a newline. It is intentionally conservative and explainable.
 */
export function isDefinitionAnswerClose(answer: string, reference: string): boolean {
  const studentTokens = meaningfulTokens(answer);
  if (studentTokens.length === 0) return false;
  const alternatives = reference.split(/[|;\n]+/).map(meaningfulTokens).filter((tokens) => tokens.length > 0);
  return alternatives.some((expectedTokens) => {
    const matched = expectedTokens.filter((expected) =>
      studentTokens.some((actual) => tokensMatch(actual, expected)),
    ).length;
    return matched / expectedTokens.length >= 0.65;
  });
}

const commonWords = new Set([
  "a", "an", "the", "and", "or", "of", "to", "in", "is", "are", "for", "by", "with", "that", "which",
  "من", "في", "على", "إلى", "الى", "عن", "هو", "هي", "و", "أو", "او", "الذي", "التي", "ما", "هذا", "هذه",
]);

function meaningfulTokens(value: string): string[] {
  return value
    .toLocaleLowerCase()
    .replace(/[\u064B-\u065F\u0670]/g, "")
    .replace(/[أإآ]/g, "ا")
    .replace(/[ى]/g, "ي")
    .replace(/ة/g, "ه")
    .split(/[^\p{L}\p{N}]+/u)
    .filter((token) => token.length > 1 && !commonWords.has(token));
}

function tokensMatch(left: string, right: string): boolean {
  if (left === right || left.startsWith(right) || right.startsWith(left)) return true;
  if (Math.min(left.length, right.length) < 5) return false;
  return editDistanceAtMostOne(left, right);
}

function editDistanceAtMostOne(left: string, right: string): boolean {
  if (Math.abs(left.length - right.length) > 1) return false;
  let i = 0;
  let j = 0;
  let edits = 0;
  while (i < left.length && j < right.length) {
    if (left[i] === right[j]) { i++; j++; continue; }
    edits++;
    if (edits > 1) return false;
    if (left.length > right.length) i++;
    else if (right.length > left.length) j++;
    else { i++; j++; }
  }
  if (i < left.length || j < right.length) edits++;
  return edits <= 1;
}

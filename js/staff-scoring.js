// Staff-only, temporary scoring preview. Does not write risk_evaluations or
// make lending decisions; LEF must approve the draft rating matrix first.
import {matrices} from '../scoring/matrices.js';
import {calculateScore} from '../scoring/scoring.js';
import {parseOptionalFicoScore} from './fico.js';

export function showDemoScoring(panel, application, ficoDetails = {}) {
  panel.replaceChildren();
  panel.hidden = true;
  const loanType = String(application.loan_type || '').toLowerCase();
  if (!Object.hasOwn(matrices, loanType)) return;
  panel.hidden = false;

  const isDemo = application.is_demo === true;
  const matrix = matrices[loanType];
  const title = document.createElement('h3');
  title.textContent = isDemo ? 'Test scoring calculator (staff only)' : 'Preliminary scoring worksheet (staff only)';
  const note = document.createElement('p');
  note.textContent = isDemo
    ? 'Fictional test application. Values are not saved; no result approves or declines a loan.'
    : 'FICO is self-reported by the applicant, not verified. Other factors must be supplied and reviewed by LEF staff. This draft worksheet is not saved, verified, or a lending decision.';

  const form = document.createElement('form');
  const ficoText = document.createElement('p');
  let borrowerFico = null;
  let ficoUnavailable = ficoDetails.ficoLoadFailed === true;
  if (!ficoUnavailable) {
    try {
      borrowerFico = parseOptionalFicoScore(ficoDetails.fico_score);
    } catch {
      ficoUnavailable = true;
    }
  }
  ficoText.textContent = ficoUnavailable
    ? 'Borrower FICO: unavailable. Ask your database teammate to verify migration 06 and authorized detail access.'
    : borrowerFico === null
      ? 'Borrower FICO: not provided.'
      : `Borrower-reported FICO: ${borrowerFico} (unverified).`;

  const inputs = matrix.criteria.map(({field, label}) => {
    const wrapper = document.createElement('label');
    wrapper.style.display = 'block';
    wrapper.style.margin = '0.6rem 0';
    if (field === 'fico' && (borrowerFico !== null || !isDemo || ficoUnavailable)) {
      // Do not let staff silently overwrite a real borrower's reported score.
      wrapper.textContent = label + ': ' + (borrowerFico === null ? 'Unavailable' : String(borrowerFico));
      form.append(wrapper);
      return [field, null];
    }
    const control = field === 'character' ? document.createElement('select') : document.createElement('input');
    if (field === 'character') {
      ['', 'strong', 'medium', 'weak'].forEach(value => control.add(new Option(value || 'Select recommendation', value)));
    } else {
      control.type = 'number';
      control.min = field === 'fico' ? '300' : '0';
      control.step = field === 'fico' ? '1' : 'any';
      if (field === 'fico') control.max = '850';
    }
    wrapper.append(document.createTextNode(label + ': '), control);
    form.append(wrapper);
    return [field, control];
  });

  const button = document.createElement('button');
  button.type = 'submit';
  button.className = 'action-btn';
  button.textContent = isDemo ? 'Calculate fictional score' : 'Calculate provisional score';
  const result = document.createElement('p');
  result.setAttribute('role', 'status');
  const breakdown = document.createElement('ul');
  form.append(button, result, breakdown);

  const renderScore = () => {
    const values = Object.fromEntries(inputs.map(([key, control]) => [key,
      !control ? (key === 'fico' ? borrowerFico : null)
        : control.value === '' ? null
        : key === 'character' ? control.value : control.valueAsNumber]));
    const score = calculateScore({loanType, ...values});
    const ficoFactor = score.factors.find(f => f.field === 'fico');
    if (score.rating) {
      result.textContent = `${isDemo ? 'Test' : 'Provisional'} score: ${score.totalPoints}/${score.maximumPoints} (${score.rating}). Not saved. Requires human verification.`;
    } else {
      result.textContent = ficoFactor?.points !== null && ficoFactor?.points !== undefined
        ? `FICO contribution: ${ficoFactor.points}/${ficoFactor.maxPoints} points. Complete the remaining factors to calculate a provisional total; no rating assigned yet.`
        : 'FICO contribution unavailable. A complete rating cannot be calculated until the missing information is supplied.';
    }
    breakdown.replaceChildren(...score.factors.map(factor => {
      const li = document.createElement('li');
      li.textContent = `${factor.label}: ${factor.points === null ? 'Missing or needs review' : factor.points + '/' + factor.maxPoints}`;
      return li;
    }));
  };

  form.addEventListener('submit', event => {
    event.preventDefault();
    try {renderScore();}
    catch (error) {
      result.textContent = 'Calculation unavailable: ' + (error.message || 'Invalid input');
      breakdown.replaceChildren();
    }
  });
  panel.append(title, note, ficoText, form);
  // Show the applicant's FICO point contribution immediately, before staff
  // enters the other scoring inputs. Never invent a complete rating.
  renderScore();
}

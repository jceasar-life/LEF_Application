import {test} from 'node:test';
import {strict as assert} from 'node:assert';
import {parseOptionalFicoScore} from '../js/fico.js';
import {calculateScore} from './scoring.js';
import {readDraftFields,saveDraft} from '../js/drafts.js';

// Each valid FICO interval must reach the existing (unaltered) scoring engine.
test('optional FICO input accepts valid whole scores and blanks', () => {
  assert.equal(parseOptionalFicoScore(''), null);
  assert.equal(parseOptionalFicoScore(null), null);
  assert.equal(parseOptionalFicoScore('  680 '), 680);
  assert.equal(parseOptionalFicoScore(850), 850);
  assert.equal(parseOptionalFicoScore('300'), 300);
});
test('invalid FICO input is rejected before saving', () => {
  for (const value of ['299', '851', '640.5', '-1', 'abc', '0', 'Infinity']) {
    assert.throws(() => parseOptionalFicoScore(value), /FICO score/);
  }
});
test('reported applicant FICO contributes correct points for both loan types', () => {
  for (const [fico, points] of [[300,1],[500,2],[600,3],[650,4],[700,5],[850,5]]) {
    for (const loanType of ['personal', 'business']) {
      const out = calculateScore({loanType, fico:parseOptionalFicoScore(fico)});
      assert.equal(out.factors.find(f => f.field === 'fico').points, points);
      // No invented total when the applicant has not provided all other factors.
      assert.equal(out.totalPoints, null);
      assert.equal(out.rating, null);
    }
  }
});

test('draft field mapping saves a score and preserves optional no-score drafts', () => {
  const originalFormData = globalThis.FormData;
  globalThis.FormData = class FakeFormData {
    constructor(form) { this.values = form.values; }
    get(key) { return this.values[key] ?? null; }
  };
  try {
    const values = {
      firstName:'Test', lastName:'Borrower', email:'test@example.org',
      loanType:'Personal', loanAmount:'1000', state:'TX', zip:'75935',
      monthlyIncome:'2500', monthlyExpenses:'1250', ficoScore:'680',
      gender:'Female', race:'Asian', ethnicity:'Non-Hispanic'
    };
    const completed = readDraftFields({values});
    assert.equal(completed.details.fico_score, 680);
    assert.deepEqual(completed.details.demographics,{gender:'Female',race:'Asian',ethnicity:'Non-Hispanic'});
    assert.deepEqual(readDraftFields({values:{...values,gender:'',race:'',ethnicity:''}}).details.demographics,{gender:null,race:null,ethnicity:null});
    assert.equal(completed.details.monthly_income, 2500);
    assert.equal(completed.application.requested_amount, 1000);
    assert.equal(readDraftFields({values:{...values, ficoScore:''}}).details.fico_score, null);
    assert.throws(() => readDraftFields({values:{...values, ficoScore:'850.5'}}), /FICO score/);
  } finally {
    globalThis.FormData = originalFormData;
  }
});

function fakeDraftClientWithLegacySchema() {
  const writes = [];
  const client = {from(table) {
    const query = {
      payload:null,
      update(payload) {this.payload = payload; return this;},
      select() {return this;},
      eq() {return this;},
      maybeSingle: async () => ({data:{application_id:'test-id'},error:null}),
      async single() {
        if (table === 'applications') return {data:{id:'test-id'},error:null};
        writes.push(this.payload);
        if (Object.hasOwn(this.payload,'fico_score')) return {data:null,error:{code:'PGRST204',message:"Could not find the 'fico_score' column"}};
        return {data:{application_id:'test-id'},error:null};
      }
    };
    return query;
  }};
  return {client,writes};
}
test('older schemas preserve draft saving when no FICO was entered', async () => {
  const {client,writes} = fakeDraftClientWithLegacySchema();
  const fields={application:{loan_type:'Personal',requested_amount:1000},details:{first_name:'Test',fico_score:null}};
  const state={profile:{id:'person'},application:{id:'test-id',status:'draft'}};
  const id = await saveDraft(client,{id:'user'},fields,state,'test-key');
  assert.equal(id,'test-id');
  assert.equal(writes.length,2);
  assert.equal(writes[0].fico_score,null);
  assert.equal(Object.hasOwn(writes[1],'fico_score'),false);
});
test('older schemas refuse to silently discard a reported FICO score', async () => {
  const {client,writes} = fakeDraftClientWithLegacySchema();
  const fields={application:{loan_type:'Personal',requested_amount:1000},details:{first_name:'Test',fico_score:680}};
  const state={profile:{id:'person'},application:{id:'test-id',status:'draft'}};
  await assert.rejects(() => saveDraft(client,{id:'user'},fields,state,'test-key'),/FICO database column is not installed/);
  assert.equal(writes.length,1);
});

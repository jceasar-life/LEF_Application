import {test} from 'node:test';
import {strict as assert} from 'node:assert';
import {validSignerName,missingDocumentTypes,validDisclosures,missingDemographicFields} from './official-submission.js';
test('name must match borrower',()=>{assert.equal(validSignerName(' Jane   Doe ','Jane','Doe'),true);assert.equal(validSignerName('Other Person','Jane','Doe'),false);});
test('all three document categories are required for every loan',()=>{const docs=[{document_type:'identity'},{document_type:'income'}]; for(const type of ['Personal','Business']) {assert.deepEqual(missingDocumentTypes(docs,type),['business']);assert.deepEqual(missingDocumentTypes([...docs,{document_type:'other'}],type),['business']);assert.deepEqual(missingDocumentTypes([...docs,{document_type:'business'}],type),[]);}assert.deepEqual(missingDocumentTypes([]),['identity','income','business']);});
test('disclosures require content and version',()=>{assert.equal(validDisclosures([{type:'application_attestation',version:'1',text:'Client approved text'}]),true);assert.equal(validDisclosures([]),false);assert.equal(validDisclosures([{type:'a',version:'',text:'x'}]),false);});

test('all three demographic fields must be answered before submission',()=>{
  const complete={gender:'Female',race:'Asian',ethnicity:'Hispanic'};
  assert.deepEqual(missingDemographicFields(complete),[]);
  for(const key of Object.keys(complete)) {
    for(const value of ['',null,undefined,'  ']) assert.deepEqual(missingDemographicFields({...complete,[key]:value}),[key]);
  }
  assert.deepEqual(missingDemographicFields({}),['gender','race','ethnicity']);
});

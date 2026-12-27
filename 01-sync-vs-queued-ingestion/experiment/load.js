// Open-model load: requests arrive on schedule even when responses slow down.
// Each response is logged as: id,sent_at_ms,elapsed_ms,status,duration_ms
import http from 'k6/http';
import exec from 'k6/execution';

const SCALE = Number(__ENV.SCALE || 1); // below 1 shortens the run for a smoke test
const seconds = (n) => `${Math.max(1, Math.round(n * SCALE))}s`;
const PAYLOAD = 'x'.repeat(256); // the item stays under 1 KB, so one write unit each

export const options = {
  discardResponseBodies: true,
  scenarios: {
    ingest: {
      executor: 'ramping-arrival-rate',
      startRate: 10,
      timeUnit: '1s',
      preAllocatedVUs: 300,
      maxVUs: 1500,
      stages: [
        { duration: seconds(30), target: 10 },
        { duration: '0s', target: 100 },
        { duration: seconds(180), target: 100 },
        { duration: '0s', target: 10 },
        { duration: seconds(30), target: 10 },
      ],
    },
  },
};

export default function () {
  const id = `${__ENV.RUN}-${exec.scenario.iterationInTest}`;
  const sentAt = Date.now();
  const response = http.post(
    `${__ENV.API_URL}/${__ENV.TARGET}`,
    JSON.stringify({ id, run: __ENV.RUN, sent_at: sentAt, payload: PAYLOAD }),
    { headers: { 'Content-Type': 'application/json' }, timeout: '15s' },
  );
  const elapsed = sentAt - exec.scenario.startTime;
  console.log([id, sentAt, Math.round(elapsed), response.status, response.timings.duration].join(','));
}

export function handleSummary(data) {
  const count = (name) => (data.metrics[name] ? data.metrics[name].values.count : 0);
  return {
    [__ENV.SUMMARY]: JSON.stringify({
      iterations: count('iterations'),
      dropped: count('dropped_iterations'),
    }),
  };
}

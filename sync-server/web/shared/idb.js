let opening;
function open() {
  if (!opening) opening = new Promise((resolve, reject) => {
    const request = indexedDB.open("tinycast-sync", 1);
    request.onupgradeneeded = () => {
      request.result.createObjectStore("cache");
      request.result.createObjectStore("outbox", {keyPath:"id", autoIncrement:true});
      request.result.createObjectStore("images");
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
  return opening;
}
function request(operation) {
  return new Promise((resolve, reject) => {
    operation.onsuccess = () => resolve(operation.result);
    operation.onerror = () => reject(operation.error);
  });
}
export async function transaction(stores, mode, callback) {
  const db = await open();
  const tx = db.transaction(stores, mode);
  const ended = new Promise((resolve, reject) => {
    tx.oncomplete = resolve;
    tx.onabort = () => reject(tx.error || new Error("本地存储写入失败"));
  });
  const objects = Object.fromEntries(stores.map(key => [key, tx.objectStore(key)]));
  try {
    const result = await callback(objects, request);
    await ended;
    return result;
  } catch (error) {
    try { tx.abort(); } catch {}
    await ended.catch(() => {});
    throw error;
  }
}
export const snapshot = () => transaction(["cache","outbox"], "readonly", async ({cache,outbox}, read) =>
  Promise.all([read(cache.get("state")),read(outbox.getAll())]));
export const queue = (job, file) => transaction(["outbox","images"], "readwrite", ({outbox,images}) => {
  outbox.add(job);
  if (file) images.put(file.blob, file.path);
});
export const imageFile = path => transaction(["images"], "readonly", ({images}, read) => read(images.get(path)));
export const mark = job => transaction(["outbox"], "readwrite", ({outbox}) => outbox.put(job));
export function update(fn) {
  return transaction(["cache","outbox"], "readwrite", async ({cache,outbox}, read) => {
    const [base, jobs] = await Promise.all([read(cache.get("state")),read(outbox.getAll())]);
    const result = fn(base, jobs);
    if ("base" in result) cache.put(result.base, "state");
    for (const id of result.drop || []) outbox.delete(id);
    for (const job of result.replace || []) outbox.put(job);
  });
}
export const kv = (key, value) => transaction(["cache"], value === undefined ? "readonly" : "readwrite",
  ({cache}, read) => value === undefined ? read(cache.get(key)) : read(cache.put(value, key)));

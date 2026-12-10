// Wails serves its runtime next to a window's own pages. The address is made when the page asks,
// so that a bundler leaves the import to the page.
const runtimeAddress = () => new URL("/wails/runtime.js", window.location.href).href;

export const inWindowImpl = () =>
  window.location.protocol === "wails:" || window.location.hostname === "wails.localhost";

export const loadRuntimeImpl = () => import(runtimeAddress());

export const onEventImpl = (runtime, name, heard) => {
  const stop = runtime.Events.On(name, (event) => heard(event.data));
  return () => stop();
};

export const callImpl = (runtime, id, name, argument) => runtime.Call.ByID(id, name, argument);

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

// Wails reads the menu's name and data from the element's computed style when it is right-clicked:
// the data as a quoted CSS string, URI-encoded so that no character of it ends the string (Wails.go
// decodes it).
export const offerContextMenuImpl = (name, data, element) => {
  element.style.setProperty("--custom-contextmenu", name);
  element.style.setProperty("--custom-contextmenu-data", '"' + encodeURIComponent(data) + '"');
  element.style.removeProperty("--default-contextmenu");
};

export const offerNoContextMenuImpl = (element) => {
  element.style.removeProperty("--custom-contextmenu");
  element.style.removeProperty("--custom-contextmenu-data");
  element.style.setProperty("--default-contextmenu", "hide");
};

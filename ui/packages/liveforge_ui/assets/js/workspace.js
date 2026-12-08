// Extend Petal with targeted reset and workspace context changes.
import { PetalResizable, distributeSizes } from "@petal";

export const WorkspaceResizable = {
  ...PetalResizable,
  startDrag(event) {
    PetalResizable.startDrag.call(this, event);
    if (this.dragging) this.dragging.pointerId = event.pointerId;
  },
  commit() {
    const pushEvent = this.pushEvent;
    if (pushEvent) {
      this.pushEvent = (event, payload) => pushEvent.call(this, event, {
        ...payload, id: this.el.id, context_token: this.el.dataset.contextToken || null,
      });
    }
    try {
      PetalResizable.commit.call(this);
    } finally {
      this.pushEvent = pushEvent;
    }
  },
  cancelWorkspaceDrag() {
    if (!this.dragging) return;
    const pointerId = this.dragging.pointerId;
    this.dragging.moved = false;
    PetalResizable.endDrag.call(this, { pointerId });
  },
  updated() {
    const token = this.el.dataset.contextToken || null;
    if (token === this.workspaceContextToken) {
      PetalResizable.updated.call(this);
      return;
    }
    this.cancelWorkspaceDrag();
    this.workspaceContextToken = token;
    this.collect();
    this.sizes = distributeSizes(this.constraints);
    this.apply();
  },
  mounted() {
    this.workspaceContextToken = this.el.dataset.contextToken || null;
    PetalResizable.mounted.call(this);
    this.handleEvent("workspace:reset", ({ id, context_token = null } = {}) => {
      if (id !== this.el.id || context_token !== (this.el.dataset.contextToken || null)) return;
      // The reset commits the final layout, not the abandoned drag.
      this.cancelWorkspaceDrag();
      this.collect();
      this.sizes = distributeSizes(this.constraints);
      this.apply();
      this.commit();
    });
  },
};

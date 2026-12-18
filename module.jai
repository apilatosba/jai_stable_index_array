#import "Basic";

StableIndexArray :: struct (T: Type) {
   array:         [..] StableIndexArrayElement(T);
   freedIndices:  [..] int; // every removed slot is in here exactly once
}

StableIndexArrayElement :: struct (T: Type) {
   using #as element:   T;
   __generation:        int; // i put double underscore so i hope it is less likely to have a name collsion with something in element
   __alive:             bool;
}

// typed so that a handle from one array can't be passed to an array of another type.
// generations start at 1, so a zero initialized handle is never valid: it works as a null handle.
StableIndexArrayHandle :: struct (T: Type) {
   index:         int;
   generation:    int;
}

operator == :: (a: StableIndexArrayHandle($T), b: StableIndexArrayHandle(T)) -> bool {
   return a.index == b.index && a.generation == b.generation;
}

Add :: (sia: *StableIndexArray($T), element: T) -> StableIndexArrayHandle(T) {
   index: int = ---;
   if (sia.freedIndices.count != 0) {
      index = pop(*sia.freedIndices);
   } else {
      array_add(*sia.array, .{});
      index = sia.array.count - 1;
   }

   slot := *sia.array[index];
   slot.element = element;
   slot.__generation += 1;
   slot.__alive = true;

   return .{ index, slot.__generation };
}

// returns the removed thingy
Remove :: (sia: *StableIndexArray($T), handle: StableIndexArrayHandle(T)) -> T {
   assert(IsValid(sia, handle), "removing something that is not there! (removed twice, or a stale/null handle) index: %, generation: %", handle.index, handle.generation);

   slot := *sia.array[handle.index];
   removed := slot.element;

   default: T;
   slot.element = default;
   slot.__generation += 1;   // every handle to this slot is stale from now on
   slot.__alive = false;
   array_add(*sia.freedIndices, handle.index);

   return removed;
}

// returns null for an invalid handle
Get :: (sia: *StableIndexArray($T), handle: StableIndexArrayHandle(T)) -> *T {
   if (!IsValid(sia, handle)) {
      return null;
   }

   return *sia.array[handle.index].element;
}

IsValid :: (sia: *StableIndexArray($T), handle: StableIndexArrayHandle(T)) -> bool {
   if (handle.index < 0 || handle.index >= sia.array.count) {
      return false;
   }

   slot := *sia.array[handle.index];
   return slot.__alive && slot.__generation == handle.generation;
}

Reset :: (sia: *StableIndexArray) {
   array_reset(*sia.array);
   array_reset(*sia.freedIndices);
}

// number of alive elements. array.count also counts the removed slots.
Count :: (sia: *StableIndexArray) -> int {
   return sia.array.count - sia.freedIndices.count;
}

// iterates the alive elements only. it_index counts the alive elements: 0, 1, 2, ... (it is not the slot index).
// it_handle is the element's handle, e.g. to collect the elements you want to Remove after the loop.
// adding or removing while iterating is not supported (Add can move the array).
for_expansion :: (sia: *StableIndexArray, body: Code, flags: For_Flags, iterators: Scope, body_scope: Scope) #expand {
   #assert !(flags & .REVERSE) "StableIndexArray: reverse iteration is not implemented";

   aliveIndex := 0;
   for * slot, slotIndex: sia.array {
      if !slot.__alive  continue;

      #if flags & .POINTER {
         it := *slot.element;
      } else {
         it := slot.element;
      }
      it_index := aliveIndex;
      aliveIndex += 1; // incremented before the body so a 'continue' in the body doesn't skip it
      it_handle := StableIndexArrayHandle(sia.T).{ slotIndex, slot.__generation };

      #scope_bind(iterators)(it, it_index, it_handle);
      #insert,scope(body_scope) body;
   }
}

# Emit only a fixed root name and counts of resource actions.
def action:
  if . == ["delete", "create"] or . == ["create", "delete"] then "replace"
  elif . == ["create", "forget"] then "create-and-forget"
  elif IN(["create"], ["update"], ["delete"], ["read"], ["no-op"], ["forget"]) then .[0]
  else error("Unsupported resource action")
  end;

if (.format_version | startswith("1.")) then
  (if has("resource_changes") then .resource_changes else [] end)
else error("Unsupported plan format")
end
| if type == "array" then . else error("Invalid resource changes") end
| reduce (.[] | .change.actions | action) as $action (
    {"create": 0, "update": 0, "delete": 0, "replace": 0, "read": 0,
     "no-op": 0, "forget": 0, "create-and-forget": 0};
    if has($action) then .[$action] += 1 else error("Unsupported resource action") end
  )
| [$root, .create, .update, .delete, .replace, .read, .["no-op"], .forget, .["create-and-forget"]]
| "| " + join(" | ") + " |"

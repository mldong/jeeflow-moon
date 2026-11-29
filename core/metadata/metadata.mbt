// 元数据注册表 —— 移植自 rust metadata.rs（7 字典 + HandlerRegistry，spec/07 v1.4.0）

///|
#derive(Eq, Debug)
pub(all) struct DictItem {
  value : String
  label : String
}

///|
pub fn DictItem::value(self : DictItem) -> String {
  self.value
}

///|
pub fn DictItem::label(self : DictItem) -> String {
  self.label
}

///|
/// 引擎枚举字典注册表（7 键，C24：键=wf_+枚举下划线）
pub(all) struct EnumDictRegistry {
  dicts : Map[String, Array[DictItem]]
}

///|
pub fn EnumDictRegistry::new() -> EnumDictRegistry {
  let dicts : Map[String, Array[DictItem]] = Map([])
  dicts["wf_process_define_state"] = [
    { value: "0", label: "禁用" },
    { value: "1", label: "启用" },
  ]
  dicts["wf_process_instance_state"] = [
    { value: "10", label: "进行中" },
    { value: "20", label: "已完成" },
    { value: "30", label: "已撤回" },
    { value: "40", label: "强行终止" },
    { value: "45", label: "已拒绝" },
    { value: "50", label: "挂起" },
    { value: "99", label: "已废弃" },
  ]
  dicts["wf_process_submit_type"] = [
    { value: "0", label: "发起申请" },
    { value: "1", label: "同意申请" },
    { value: "2", label: "拒绝申请" },
    { value: "3", label: "退回上一步" },
    { value: "4", label: "跳转" },
    { value: "5", label: "重新提交" },
    { value: "6", label: "退回发起人" },
    // issues/115：7 TRANSFER 转办（spec/07 字典行 + spec/06 §2.8）
    { value: "7", label: "转办" },
    // 20 的 label 对齐 spec/07（旧值 "拒绝申请(会签)" 与 2 撞文案，前端下拉无法区分）
    { value: "20", label: "会签拒绝" },
  ]
  dicts["wf_process_task_state"] = [
    { value: "10", label: "进行中" },
    { value: "20", label: "已完成" },
    { value: "30", label: "已撤回" },
    { value: "40", label: "强行终止" },
    { value: "50", label: "挂起" },
    { value: "99", label: "已废弃" },
  ]
  dicts["wf_process_task_type"] = [
    { value: "0", label: "主办" },
    { value: "1", label: "协办" },
    { value: "2", label: "记录" },
  ]
  dicts["wf_process_task_perform_type"] = [
    { value: "0", label: "普通参与" },
    { value: "1", label: "会签参与" },
  ]
  dicts["wf_countersign_type"] = [
    { value: "0", label: "并行会签" },
    { value: "1", label: "串行会签" },
  ]
  { dicts, }
}

///|
pub fn EnumDictRegistry::list_dict_keys(self : EnumDictRegistry) -> Array[String] {
  let keys : Array[String] = []
  for k, _ in self.dicts {
    keys.push(k)
  }
  @model.sort_strings(keys)
  keys
}

///|
pub fn EnumDictRegistry::get_dict(self : EnumDictRegistry, key : String) -> Array[DictItem]? {
  self.dicts.get(key)
}

///|
#derive(Eq, Debug)
pub(all) struct HandlerMeta {
  handler_type : String // 如 "AssignmentHandler"
  class_name : String // Java FQCN
  display_name : String
  order : Int
  group : String
}

///|
pub fn HandlerMeta::make(
  handler_type : String,
  class_name : String,
  display_name : String,
  order : Int,
  group : String
) -> HandlerMeta {
  { handler_type, class_name, display_name, order, group }
}

///|
pub fn HandlerMeta::class_name(self : HandlerMeta) -> String {
  self.class_name
}

///|
pub fn HandlerMeta::display_name(self : HandlerMeta) -> String {
  self.display_name
}

///|
pub fn HandlerMeta::order(self : HandlerMeta) -> Int {
  self.order
}

///|
pub fn HandlerMeta::handler_type(self : HandlerMeta) -> String {
  self.handler_type
}

///|
pub fn HandlerMeta::group(self : HandlerMeta) -> String {
  self.group
}

///|
/// handler 元数据注册表
pub(all) struct HandlerRegistry {
  handlers : Array[HandlerMeta]
}

///|
pub fn HandlerRegistry::new() -> HandlerRegistry {
  let handlers : Array[HandlerMeta] = []
  let ah = "AssignmentHandler"
  handlers.push({
    handler_type: ah,
    class_name: "com.mldong.jeeflow.interceptor.impl.OperatorAssignmentHandler",
    display_name: "流程发起人",
    order: -9999,
    group: "built-in",
  })
  handlers.push({
    handler_type: ah,
    class_name: "com.mldong.jeeflow.interceptor.impl.OrgUserAssignmentHandlers$ApplicantDeptLeaderAssignmentHandler",
    display_name: "发起人所属部门经理",
    order: 10,
    group: "built-in",
  })
  handlers.push({
    handler_type: ah,
    class_name: "com.mldong.jeeflow.interceptor.impl.OrgUserAssignmentHandlers$ApplicantDeptMainLeaderAssignmentHandler",
    display_name: "发起人所属部门分管领导",
    order: 20,
    group: "built-in",
  })
  handlers.push({
    handler_type: ah,
    class_name: "com.mldong.jeeflow.interceptor.impl.OrgUserAssignmentHandlers$DeptLeaderAssignmentHandler",
    display_name: "当前用户所属部门经理",
    order: 30,
    group: "built-in",
  })
  handlers.push({
    handler_type: ah,
    class_name: "com.mldong.jeeflow.interceptor.impl.OrgUserAssignmentHandlers$DeptMainLeaderAssignmentHandler",
    display_name: "当前用户所属部门分管领导",
    order: 40,
    group: "built-in",
  })
  handlers.push({
    handler_type: ah,
    class_name: "com.mldong.jeeflow.interceptor.impl.FormFieldAssigneeHandler",
    display_name: "根据表单字段值分配参与者",
    order: 50,
    group: "built-in",
  })
  handlers.push({
    handler_type: ah,
    class_name: "com.mldong.jeeflow.interceptor.impl.OrgUserAssignmentHandlers$TaskRoleAssigneeHandler",
    display_name: "根据任务节点唯一编码关联角色分配参与者",
    order: 60,
    group: "built-in",
  })
  handlers.push({
    handler_type: ah,
    class_name: "com.mldong.jeeflow.interceptor.impl.OrgUserAssignmentHandlers$TaskPostAssigneeHandler",
    display_name: "根据任务节点唯一编码关联岗位分配参与者",
    order: 65,
    group: "built-in",
  })
  handlers.push({
    handler_type: ah,
    class_name: "com.mldong.jeeflow.interceptor.impl.FormUserDeptLeaderAssignmentHandler",
    display_name: "表单指定用户所属部门经理",
    order: 70,
    group: "built-in",
  })
  handlers.push({
    handler_type: ah,
    class_name: "com.mldong.jeeflow.interceptor.impl.FormUserDeptMainLeaderAssignmentHandler",
    display_name: "表单指定用户所属部门分管领导",
    order: 80,
    group: "built-in",
  })
  handlers.push({
    handler_type: ah,
    class_name: "com.mldong.jeeflow.interceptor.impl.FormDeptLeaderAssignmentHandler",
    display_name: "表单指定部门负责人",
    order: 90,
    group: "built-in",
  })
  handlers.push({
    handler_type: ah,
    class_name: "com.mldong.jeeflow.interceptor.impl.FormDeptMainLeaderAssignmentHandler",
    display_name: "表单指定部门分管领导",
    order: 100,
    group: "built-in",
  })
  handlers.push({
    handler_type: ah,
    class_name: "com.mldong.jeeflow.interceptor.impl.FormPostAssignmentHandler",
    display_name: "表单指定岗位分配参与者",
    order: 110,
    group: "built-in",
  })
  // issues/260：六枚内置候选处理类，注册名逐字等于 Java FQCN。
  let ch = "CandidateHandler"
  handlers.push({
    handler_type: ch,
    class_name: "com.mldong.jeeflow.interceptor.impl.GlobalCandidateHandler",
    display_name: "指定用户和角色候选人",
    order: -9999,
    group: "built-in",
  })
  handlers.push({
    handler_type: ch,
    class_name: "com.mldong.jeeflow.interceptor.impl.PostCandidateHandler",
    display_name: "指定岗位候选人",
    order: 120,
    group: "built-in",
  })
  handlers.push({
    handler_type: ch,
    class_name: "com.mldong.jeeflow.interceptor.impl.DeptLeaderCandidateHandler",
    display_name: "指定部门负责人候选人",
    order: 130,
    group: "built-in",
  })
  handlers.push({
    handler_type: ch,
    class_name: "com.mldong.jeeflow.interceptor.impl.DeptMainLeaderCandidateHandler",
    display_name: "指定部门分管领导候选人",
    order: 140,
    group: "built-in",
  })
  handlers.push({
    handler_type: ch,
    class_name: "com.mldong.jeeflow.interceptor.impl.SameAsAssigneeCandidateHandler",
    display_name: "与下一节点办理人一致候选人",
    order: 150,
    group: "built-in",
  })
  handlers.push({
    handler_type: ch,
    class_name: "com.mldong.jeeflow.interceptor.impl.FormFieldCandidateHandler",
    display_name: "表单字段候选人",
    order: 160,
    group: "built-in",
  })
  // Default ActionPermissionProvider
  handlers.push({
    handler_type: "ActionPermissionProvider",
    class_name: "com.mldong.jeeflow.spi.DefaultActionPermissionProvider",
    display_name: "action 权限码默认映射（boot3 注解语义归纳）",
    order: 0,
    group: "built-in",
  })
  { handlers, }
}

///|
pub fn HandlerRegistry::register(self : HandlerRegistry, meta : HandlerMeta) -> Unit {
  self.handlers.push(meta)
}

///|
pub fn HandlerRegistry::list_handlers(self : HandlerRegistry, handler_type : String) -> Array[HandlerMeta] {
  let out : Array[HandlerMeta] = []
  for h in self.handlers {
    if h.handler_type == handler_type {
      out.push(h)
    }
  }
  // 自写插入排序（order 升序，绕 core sort wasm 问题）
  for i in 1..<out.length() {
    let key = out[i]
    let mut j = i - 1
    while j >= 0 && out[j].order > key.order {
      out[j + 1] = out[j]
      j = j - 1
    }
    out[j + 1] = key
  }
  out
}

///|
pub fn HandlerRegistry::list_handlers_group(
  self : HandlerRegistry,
  handler_type : String,
  group : String
) -> Array[HandlerMeta] {
  let out : Array[HandlerMeta] = []
  for h in self.handlers {
    if h.handler_type == handler_type && h.group == group {
      out.push(h)
    }
  }
  // 自写插入排序（order 升序，绕 core sort wasm 问题）
  for i in 1..<out.length() {
    let key = out[i]
    let mut j = i - 1
    while j >= 0 && out[j].order > key.order {
      out[j + 1] = out[j]
      j = j - 1
    }
    out[j + 1] = key
  }
  out
}

///|
pub fn HandlerRegistry::list_handler_types(self : HandlerRegistry) -> Array[String] {
  let seen : Map[String, Unit] = Map([])
  for h in self.handlers {
    seen[h.handler_type] = ()
  }
  let types : Array[String] = []
  for t, _ in seen {
    types.push(t)
  }
  @model.sort_strings(types)
  types
}

///|
pub fn HandlerRegistry::all_handlers(self : HandlerRegistry) -> Array[HandlerMeta] {
  self.handlers
}


// ── 显式 extend（implicit_impl_as_method 弃办：impl 的方法不再被隐式提升为常规方法）──
// 由 scripts/moon_warn_w2.py 从编译器消息里生成；一行一个 (类型, trait)，可 diff 可复审。
pub extend DictItem with Eq::{equal, not_equal}
pub extend DictItem with Debug::{to_repr}
pub extend HandlerMeta with Eq::{equal, not_equal}
pub extend HandlerMeta with Debug::{to_repr}

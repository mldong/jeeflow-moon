// issues/260：引擎构造即注册六枚内置候选处理类，防止“元数据有、运行时无”。

///|
async test "ch-engine: Engine::make 后六枚 CandidateHandler 均可按 Java FQCN 解析" {
  let repo = @mem.MemoryRepository::new()
  let ctx = @spi.Ctx::new(repo, repo)
  let _engine = @engine.Engine::make(ctx)
  let names = [
    "com.mldong.jeeflow.interceptor.impl.GlobalCandidateHandler",
    "com.mldong.jeeflow.interceptor.impl.PostCandidateHandler",
    "com.mldong.jeeflow.interceptor.impl.DeptLeaderCandidateHandler",
    "com.mldong.jeeflow.interceptor.impl.DeptMainLeaderCandidateHandler",
    "com.mldong.jeeflow.interceptor.impl.SameAsAssigneeCandidateHandler",
    "com.mldong.jeeflow.interceptor.impl.FormFieldCandidateHandler",
  ]
  let metas = @metadata.HandlerRegistry::new().list_handlers("CandidateHandler")
  assert_eq(metas.length(), names.length())
  for name in names {
    assert_true(ctx.find_candidate_handler(name) is Some(_))
  }
}

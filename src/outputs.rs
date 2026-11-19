use crate::bridge::Value;
use smithay_client_toolkit::output::OutputState;

pub fn collect_outputs(output_state: &OutputState) -> Value {
    let mut list = Vec::new();

    for output in output_state.outputs() {
        if let Some(info) = output_state.info(&output) {
            let (w, h) = if let Some(logical) = info.logical_size {
                (logical.0, logical.1)
            } else if let Some(current_mode) = info.modes.iter().find(|m| m.current) {
                let s = info.scale_factor.max(1);
                (current_mode.dimensions.0 / s, current_mode.dimensions.1 / s)
            } else {
                (1920, 1080)
            };

            let name = info
                .name
                .clone()
                .unwrap_or_else(|| format!("Output-{}", info.id));

            let map = vec![
                (Value::String("id".into()), Value::Int(info.id as i64)),
                (Value::String("name".into()), Value::String(name)),
                (Value::String("width".into()), Value::Float(w as f64)),
                (Value::String("height".into()), Value::Float(h as f64)),
                (
                    Value::String("scale".into()),
                    Value::Float(info.scale_factor.max(1) as f64),
                ),
            ];
            list.push(Value::Map(map));
        }
    }

    Value::List(list)
}

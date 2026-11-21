use crate::bridge::Value;
use smithay_client_toolkit::output::{OutputInfo, OutputState};
use wayland_client::protocol::wl_output::{Subpixel, Transform};

fn subpixel_value(subpixel: Subpixel) -> i64 {
    match subpixel {
        Subpixel::Unknown => 0,
        Subpixel::None => 1,
        Subpixel::HorizontalRgb => 2,
        Subpixel::HorizontalBgr => 3,
        Subpixel::VerticalRgb => 4,
        Subpixel::VerticalBgr => 5,
        _ => 0,
    }
}

fn subpixel_name(subpixel: Subpixel) -> &'static str {
    match subpixel {
        Subpixel::Unknown => "unknown",
        Subpixel::None => "none",
        Subpixel::HorizontalRgb => "horizontal-rgb",
        Subpixel::HorizontalBgr => "horizontal-bgr",
        Subpixel::VerticalRgb => "vertical-rgb",
        Subpixel::VerticalBgr => "vertical-bgr",
        _ => "unknown",
    }
}

pub fn transform_value(transform: Transform) -> i64 {
    match transform {
        Transform::Normal => 0,
        Transform::_90 => 1,
        Transform::_180 => 2,
        Transform::_270 => 3,
        Transform::Flipped => 4,
        Transform::Flipped90 => 5,
        Transform::Flipped180 => 6,
        Transform::Flipped270 => 7,
        _ => 0,
    }
}

pub fn transform_name(transform: Transform) -> &'static str {
    match transform {
        Transform::Normal => "normal",
        Transform::_90 => "90",
        Transform::_180 => "180",
        Transform::_270 => "270",
        Transform::Flipped => "flipped",
        Transform::Flipped90 => "flipped-90",
        Transform::Flipped180 => "flipped-180",
        Transform::Flipped270 => "flipped-270",
        _ => "normal",
    }
}

fn mode_value(mode: &smithay_client_toolkit::output::Mode) -> Value {
    Value::Map(vec![
        (
            Value::String("width".into()),
            Value::Int(mode.dimensions.0 as i64),
        ),
        (
            Value::String("height".into()),
            Value::Int(mode.dimensions.1 as i64),
        ),
        (
            Value::String("refreshMilliHz".into()),
            Value::Int(mode.refresh_rate as i64),
        ),
        (Value::String("current".into()), Value::Bool(mode.current)),
        (
            Value::String("preferred".into()),
            Value::Bool(mode.preferred),
        ),
    ])
}

pub fn output_info_value(info: &OutputInfo) -> Value {
    Value::Map(vec![
        (Value::String("id".into()), Value::Int(info.id as i64)),
        (
            Value::String("name".into()),
            info.name.clone().map(Value::String).unwrap_or(Value::Null),
        ),
        (
            Value::String("description".into()),
            info.description
                .clone()
                .map(Value::String)
                .unwrap_or(Value::Null),
        ),
        (
            Value::String("make".into()),
            Value::String(info.make.clone()),
        ),
        (
            Value::String("model".into()),
            Value::String(info.model.clone()),
        ),
        (
            Value::String("location".into()),
            Value::Map(vec![
                (
                    Value::String("x".into()),
                    Value::Int(info.location.0 as i64),
                ),
                (
                    Value::String("y".into()),
                    Value::Int(info.location.1 as i64),
                ),
            ]),
        ),
        (
            Value::String("physicalSize".into()),
            Value::Map(vec![
                (
                    Value::String("width".into()),
                    Value::Int(info.physical_size.0 as i64),
                ),
                (
                    Value::String("height".into()),
                    Value::Int(info.physical_size.1 as i64),
                ),
            ]),
        ),
        (
            Value::String("subpixel".into()),
            Value::Int(subpixel_value(info.subpixel)),
        ),
        (
            Value::String("subpixelName".into()),
            Value::String(subpixel_name(info.subpixel).to_string()),
        ),
        (
            Value::String("transform".into()),
            Value::Int(transform_value(info.transform)),
        ),
        (
            Value::String("transformName".into()),
            Value::String(transform_name(info.transform).to_string()),
        ),
        (
            Value::String("scale".into()),
            Value::Int(info.scale_factor.max(1) as i64),
        ),
        (
            Value::String("modes".into()),
            Value::List(info.modes.iter().map(mode_value).collect()),
        ),
        (
            Value::String("logicalPosition".into()),
            info.logical_position
                .map(|(x, y)| {
                    Value::Map(vec![
                        (Value::String("x".into()), Value::Int(x as i64)),
                        (Value::String("y".into()), Value::Int(y as i64)),
                    ])
                })
                .unwrap_or(Value::Null),
        ),
        (
            Value::String("logicalSize".into()),
            info.logical_size
                .map(|(w, h)| {
                    Value::Map(vec![
                        (Value::String("width".into()), Value::Int(w as i64)),
                        (Value::String("height".into()), Value::Int(h as i64)),
                    ])
                })
                .unwrap_or(Value::Null),
        ),
    ])
}

pub fn collect_outputs(output_state: &OutputState) -> Value {
    let mut list = Vec::new();
    for output in output_state.outputs() {
        if let Some(info) = output_state.info(&output) {
            list.push(output_info_value(&info));
        }
    }
    Value::List(list)
}

pub fn output_value(output_state: &OutputState, output_id: i64) -> Option<Value> {
    output_state
        .outputs()
        .find(|output| {
            output_state
                .info(output)
                .map(|info| info.id as i64 == output_id)
                .unwrap_or(false)
        })
        .and_then(|output| output_state.info(&output))
        .map(|info| output_info_value(&info))
}
